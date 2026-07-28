#' Fit the standard Fay-Herriot model
#'
#' Auxiliaries are treated as known constants (CLAUDE.md section A5.1): use
#' when they come from a complete census or administrative register.
#' Estimation is by REML by default; `variance_method` exposes ML and the
#' Li-Lahiri/Yoshimori-Lahiri adjusted REML/ML variants as advanced options
#' (the robust variants `"reblup"`/`"reblupbc"` are out of scope for v1 per
#' section A5.4 and are not accepted here). MSE and CV are always produced.
#'
#' Out-of-sample domains (rows with a missing `direct_est`, per section A4)
#' are handled natively by `emdi::fh()`: they need only remain present, with
#' `NA` in the response/variance columns and their auxiliaries populated
#' (already enforced by Phase 2's `validate_data()`), and `emdi::fh()`
#' produces a synthetic prediction and MSE for them directly.
#'
#' A random-effect variance at or near zero -- the model collapsing to a
#' synthetic regression estimator -- is detected explicitly (relative to the
#' average in-sample sampling variance, since `sigmau2`'s raw scale depends
#' on the response's units) and surfaced as a warning on the returned
#' result, per section A5.1; it is never silently absorbed into a
#' technically-successful fit with no visible signal.
#'
#' Non-convergence (including a genuinely singular fit, e.g. from
#' near-perfectly collinear auxiliaries too subtle for the Phase 2
#' collinearity check to catch) is caught and returned as a translated
#' `error`, never a raw R condition.
#'
#' @param validated The validated data object from [validate_data()].
#'   Must have `valid == TRUE`.
#' @param variance_method Character, one of
#'   `sae_estimation_config$standard_variance_methods`. Defaults to
#'   `sae_estimation_config$default_variance_method` (`"reml"`).
#' @param mse_type Character, `emdi::fh()`'s `mse_type` for the standard
#'   model. Defaults to `"analytical"`, which is fast and emits no
#'   per-domain progress. Same input/output shape as [fit_fh_me()]: if set
#'   to `"jackknife"` it emits per-domain progress the same way, and
#'   `progress_callback` is honoured identically.
#' @param progress_callback Optional function taking `(current, total)`.
#'   See [fit_fh_me()] for why this is a plain callback rather than a
#'   direct Shiny dependency.
#' @return The uniform result list documented at
#'   [build_estimation_result()] / [build_estimation_error()].
fit_fh_standard <- function(validated, variance_method = sae_estimation_config$default_variance_method,
                            mse_type = "analytical", progress_callback = NULL) {
  stopifnot(isTRUE(validated$valid))

  if (!variance_method %in% sae_estimation_config$standard_variance_methods) {
    return(build_estimation_error(
      "fh_standard",
      estimation_issue(
        rule = "fh_bad_variance_method", severity = "error",
        key = "\"%s\" is not a supported variance-estimation method for the standard model.",
        params = list(variance_method)
      )
    ))
  }

  roles <- validated$roles
  combined_data <- validated$data
  combined_data[[".direct_var_transformed"]] <- validated$direct_var_values

  rhs <- if (length(roles$auxiliaries) == 0) "1" else paste(roles$auxiliaries, collapse = " + ")
  fixed <- stats::as.formula(paste(roles$direct_est, "~", rhs))
  n_in_sample <- sum(!validated$out_of_sample)

  fit <- tryCatch(
    withCallingHandlers(
      {
        invisible(utils::capture.output(
          result <- emdi::fh(
            fixed = fixed, vardir = ".direct_var_transformed", combined_data = combined_data,
            domains = roles$domain_id, method = variance_method, MSE = TRUE, mse_type = mse_type
          )
        ))
        result
      },
      # emdi::fh() emits its informational notes (e.g. "model selection
      # criteria are only computed based on the in-sample domains"), and
      # per-domain jackknife progress if mse_type = "jackknife", via
      # message(), not cat() -- capture.output() alone (stdout only) does
      # not touch it; confirmed by direct testing, not assumed from
      # Phase 0's spike. See fit_fh_me() for the identical pattern.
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
      "fh_standard",
      estimation_issue(
        rule = "fh_non_convergence", severity = "error",
        key = "The standard Fay-Herriot model did not converge for this data and these settings. This can happen with too few domains, near-perfect collinearity among auxiliaries, or extreme sampling variances. Try a different variance-estimation method, remove a highly correlated auxiliary, or check the data for these issues."
      )
    ))
  }

  build_estimation_result(fit, "fh_standard", variance_method, mse_type)
}

register_estimation_method("fh_standard", "Standard Fay-Herriot (census/register auxiliaries)", fit_fh_standard)
