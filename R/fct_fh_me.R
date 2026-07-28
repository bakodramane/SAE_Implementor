#' Build the FH-ME `Ci` array
#'
#' The exact contract carried over from prior verified work against the
#' `emdi` API (CLAUDE.md section A5.2, reproduced in the Phase 0 spike
#' against `emdi`'s own `eusilcA_smpAgg`/`Var_Cash` example):
#'
#' - dimension order `(p+1) x (p+1) x m`, `p` auxiliaries, `m` domains;
#' - the intercept is padded at `[1, 1, i]`, left at zero;
#' - every off-diagonal entry is a zero populated by construction (the
#'   `array(0, ...)` initialisation), never left as `NA`;
#' - auxiliary `j`'s own sampling variance for domain `i` sits on the
#'   diagonal at `[j + 1, j + 1, i]`, offset by one to make room for the
#'   intercept row/column.
#'
#' Kept as its own pure function, separate from [fit_fh_me()], specifically
#' so the dedicated structure test CLAUDE.md section A11 requires can
#' assert this contract directly -- this is the exact piece of logic that,
#' built wrong, produces a model that fits without error and is silently
#' incorrect (section A5.2).
#'
#' @param aux_variance_matrix Numeric matrix, `m` rows by `p` columns:
#'   column `j` holds every domain's value of auxiliary `j`'s own sampling
#'   variance, in the same left-to-right order the auxiliaries appear in
#'   the model formula. Must not contain `NA` (see [fit_fh_me()], which
#'   enforces this on every domain including out-of-sample ones before
#'   calling this function -- an `NA` here is not a data-entry edge case to
#'   tolerate, it is a precondition failure).
#' @return A numeric array of dimension `(p + 1) x (p + 1) x m`.
build_ci_array <- function(aux_variance_matrix) {
  stopifnot(is.matrix(aux_variance_matrix), !anyNA(aux_variance_matrix))
  m <- nrow(aux_variance_matrix)
  p <- ncol(aux_variance_matrix)
  Ci <- array(0, dim = c(p + 1, p + 1, m)) # nolint: object_name_linter. Matches CLAUDE.md section A5.2's own notation for this array.
  for (j in seq_len(p)) {
    Ci[j + 1, j + 1, ] <- aux_variance_matrix[, j] # nolint: object_name_linter.
  }
  Ci
}

#' Fit the Fay-Herriot model with measurement error (Ybarra-Lohr)
#'
#' Use when auxiliaries are themselves survey estimates carrying their own
#' sampling error (CLAUDE.md section A5.2). Implemented via
#' `emdi::fh(method = "me")`, with the `Ci` array built by
#' [build_ci_array()]. `mse_type` is fixed at `"jackknife"`, the only
#' option `emdi` accepts for this method.
#'
#' **Out-of-sample domains and the `Ci` array.** Every auxiliary selected
#' for the ME model must have a non-missing paired sampling-variance value
#' for *every* domain, including out-of-sample ones -- even though those
#' domains contribute no direct estimate and are not part of model fitting.
#' This was verified empirically rather than assumed: substituting any
#' placeholder (zero, or the in-sample mean) at an out-of-sample domain's
#' `Ci` position measurably changes the fitted coefficients, `sigmau2`,
#' and even the in-sample predictions -- not merely the affected domain's
#' own synthetic prediction. `emdi::fh(method = "me")` appears to use the
#' full `Ci` array, not just its in-sample rows, somewhere in fitting.
#' Guessing a placeholder there would therefore produce a model that fits
#' without error and depends on an arbitrary, non-scientific choice --
#' precisely the failure section A1's first design principle forbids. This
#' function refuses with a translated error instead of guessing.
#'
#' @param validated The validated data object from [validate_data()]. Must
#'   have `valid == TRUE` and `aux_mode == "survey"`.
#' @param progress_callback Optional function taking `(current, total)`,
#'   called once per jackknife replicate as `emdi::fh()` fits it (`total`
#'   is the in-sample domain count). Deliberately a plain callback, not a
#'   Shiny dependency, so this function stays unit-testable outside a
#'   reactive context; `mod_estimate.R` supplies one that calls
#'   `shiny::incProgress()`. `emdi::fh()` emits this progress via
#'   `message()`, one call per domain (e.g. `"domain =1"`) -- intercepting
#'   it here both extracts real progress and is what suppresses the spam
#'   from the console (a plain `capture.output()` does not, since it only
#'   captures stdout and this is stderr; confirmed by direct testing, not
#'   assumed from Phase 0's spike).
#' @return The uniform result list documented at
#'   [build_estimation_result()] / [build_estimation_error()].
fit_fh_me <- function(validated, progress_callback = NULL) {
  stopifnot(isTRUE(validated$valid), identical(validated$aux_mode, "survey"))

  roles <- validated$roles
  combined_data <- validated$data
  combined_data[[".direct_var_transformed"]] <- validated$direct_var_values

  aux_variance_cols <- vapply(roles$auxiliaries, function(aux) validated$aux_variance_map[[aux]], character(1))
  missing_pairing <- roles$auxiliaries[is.na(aux_variance_cols) | !nzchar(aux_variance_cols)]
  if (length(missing_pairing) > 0) {
    return(build_estimation_error(
      "fh_me",
      estimation_issue(
        rule = "fh_me_missing_pairing", severity = "error",
        key = "Auxiliary \"%s\" has no paired sampling-variance column assigned; the measurement-error model cannot be fitted.",
        params = list(missing_pairing[1])
      )
    ))
  }

  aux_variance_matrix <- as.matrix(combined_data[, aux_variance_cols, drop = FALSE])
  storage.mode(aux_variance_matrix) <- "double"
  na_rows <- which(rowSums(is.na(aux_variance_matrix)) > 0)
  if (length(na_rows) > 0) {
    bad_aux <- aux_variance_cols[colSums(is.na(aux_variance_matrix)) > 0][1]
    return(build_estimation_error(
      "fh_me",
      estimation_issue(
        rule = "fh_me_missing_variance_for_domain", severity = "error",
        key = "The sampling-variance column \"%s\" is missing a value for %d domain(s), including out-of-sample domains. In measurement-error mode, every domain -- including those without a direct estimate -- needs its auxiliary's sampling variance; it cannot be guessed.",
        params = list(bad_aux, length(na_rows))
      )
    ))
  }

  Ci <- build_ci_array(aux_variance_matrix) # nolint: object_name_linter. Matches CLAUDE.md section A5.2's own notation for this array.

  rhs <- paste(roles$auxiliaries, collapse = " + ")
  fixed <- stats::as.formula(paste(roles$direct_est, "~", rhs))
  n_in_sample <- sum(!validated$out_of_sample)

  fit <- tryCatch(
    withCallingHandlers(
      {
        invisible(utils::capture.output(
          result <- emdi::fh(
            fixed = fixed, vardir = ".direct_var_transformed", combined_data = combined_data,
            domains = roles$domain_id, method = "me", Ci = Ci, MSE = TRUE, mse_type = "jackknife"
          )
        ))
        result
      },
      # emdi::fh()'s jackknife MSE emits one message() per domain (e.g.
      # "domain =1") plus a handful of informational notes -- intercepting
      # every message here both extracts real progress for
      # progress_callback and is what suppresses the console spam, since
      # capture.output() (stdout only) never touched it (see the
      # docs/DEVELOPMENT.md note this phase adds).
      message = function(m) {
        if (!is.null(progress_callback)) {
          txt <- conditionMessage(m)
          domain_num <- regmatches(txt, regexpr("(?<=domain =)[0-9]+", txt, perl = TRUE))
          if (length(domain_num) == 1 && nzchar(domain_num)) {
            progress_callback(as.integer(domain_num), n_in_sample)
          }
        }
        invokeRestart("muffleMessage")
      },
      warning = function(w) invokeRestart("muffleWarning")
    ),
    error = function(e) e
  )

  if (inherits(fit, "error")) {
    return(build_estimation_error(
      "fh_me",
      estimation_issue(
        rule = "fh_me_non_convergence", severity = "error",
        key = "The measurement-error Fay-Herriot model did not converge for this data and these settings. This can happen with too few domains, near-perfect collinearity among auxiliaries, or extreme sampling variances. Remove a highly correlated auxiliary, or check the data for these issues."
      )
    ))
  }

  build_estimation_result(fit, "fh_me", "me", "jackknife")
}

register_estimation_method("fh_me", "Fay-Herriot with measurement error (survey auxiliaries)", fit_fh_me)
