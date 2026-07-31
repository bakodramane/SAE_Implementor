#' Build the uniform result for a successful spatial fit
#'
#' A dedicated builder, not [build_estimation_result()], because a spatial
#' `emdi::fh()` fit differs from the standard/ME shape in two ways that
#' matter for correctness, both verified empirically against native R
#' (`docs/spatial-spike/`, and this phase's own exploration -- never
#' assumed from the standard/ME case):
#'
#' 1. **`emdi::estimators()` silently drops out-of-sample domains entirely**
#'    for a spatial fit with out-of-sample domains present (`$ind` comes
#'    back with zero rows) -- reusing [build_estimation_result()], which
#'    calls `emdi::estimators()`, would make every out-of-sample domain
#'    vanish from the estimates table with no error and no explanation,
#'    exactly the silent-wrong-numbers failure principle 1 forbids. This
#'    function reads `fit$ind`/`fit$MSE` directly instead, the same
#'    approach the feasibility spike used and verified.
#' 2. **`fit$model$variance` is a one-row data frame** (`correlation`,
#'    `variance`, `convergence`), not the bare numeric scalar the
#'    standard/ME models return.
#'
#' **Invariant 1 (CLAUDE.md section A5.5) is implemented here, not
#' upstream.** `fit$MSE$FH` is `NA` for every out-of-sample domain (`emdi`
#' does not implement an out-of-sample MSE for the spatial model, by its
#' own explicit design) -- `has_mse` records that per domain rather than
#' leaving callers to infer it from an `NA`, so downstream diagnostics/
#' report/dashboard code (Phase S3/S4) has one unambiguous field to check
#' rather than re-deriving the rule. **No `model_mse`/`model_cv`/quality
#' classification may ever be fabricated where `has_mse` is `FALSE`.**
#'
#' @param fit An `emdi`-class object returned by `emdi::fh(correlation =
#'   "spatial")`.
#' @param variance_method Character, the `method` argument `fh()` was
#'   called with.
#' @param config List as [sae_estimation_config].
#' @return The uniform result list (see [build_estimation_result()] for
#'   the shared field set), plus `spatial_correlation` (the fitted SAR
#'   parameter) and an `estimates` data frame carrying the additional
#'   `has_mse` (logical) column.
build_spatial_estimation_result <- function(fit, variance_method, config = sae_estimation_config) {
  ind <- fit$ind
  mse <- fit$MSE
  merged <- merge(ind, mse, by = "Domain", suffixes = c("", "_mse"), sort = FALSE)
  merged <- merged[match(as.character(ind$Domain), as.character(merged$Domain)), ]
  stopifnot(identical(merged$Out, merged$Out_mse)) # sanity: both tables agree on which domains are out-of-sample

  has_mse <- !is.na(merged$FH_mse)
  direct_cv <- ifelse(is.na(merged$Direct) | is.na(merged$Direct_mse), NA_real_, sqrt(merged$Direct_mse) / merged$Direct)
  model_cv <- ifelse(!has_mse, NA_real_, sqrt(merged$FH_mse) / merged$FH)

  estimates <- data.frame(
    domain_id = as.character(merged$Domain),
    direct_est = merged$Direct,
    direct_mse = merged$Direct_mse,
    direct_cv = direct_cv,
    model_est = merged$FH,
    model_mse = ifelse(has_mse, merged$FH_mse, NA_real_),
    model_cv = model_cv,
    out_of_sample = merged$Out == 1,
    has_mse = has_mse,
    stringsAsFactors = FALSE
  )

  variance_row <- fit$model$variance
  sigmau2 <- variance_row$variance
  spatial_correlation <- variance_row$correlation
  mean_vardir <- mean(fit$framework$vardir, na.rm = TRUE)
  collapsed <- isTRUE(mean_vardir > 0) && (sigmau2 / mean_vardir) < config$sigmau2_collapse_ratio

  raw_coef <- fit$model$coefficients
  coefficients <- data.frame(
    term = rownames(raw_coef), estimate = raw_coef$coefficients, std_error = raw_coef$std.error,
    t_value = raw_coef$t.value, p_value = raw_coef$p.value,
    stringsAsFactors = FALSE, row.names = NULL
  )

  warnings <- list()
  if (collapsed) {
    warnings[[length(warnings) + 1]] <- estimation_issue(
      rule = "sigmau2_collapsed", severity = "warning",
      key = "The estimated between-domain variance is at or near zero (%.4g, versus an average sampling variance of %.4g). The model has collapsed to a synthetic regression estimator: domain-specific direct estimates contribute almost nothing, and every domain shrinks almost entirely to the regression prediction. Interpret the results with this in mind.",
      params = list(sigmau2, mean_vardir)
    )
  }
  n_out_of_sample <- sum(estimates$out_of_sample)
  if (n_out_of_sample > 0) {
    warnings[[length(warnings) + 1]] <- estimation_issue(
      rule = "fh_spatial_oos_no_mse", severity = "warning",
      key = "%d out-of-sample domain(s) received a spatial point estimate only: the spatial model provides no MSE (and therefore no CV or quality class) for out-of-sample domains. These domains are marked accordingly and must not be shown a CV or a publication verdict.",
      params = list(n_out_of_sample)
    )
  }

  list(
    method = "fh_spatial", converged = TRUE, collapsed = collapsed, sigmau2 = sigmau2,
    spatial_correlation = spatial_correlation,
    coefficients = coefficients, estimates = estimates, variance_method = variance_method,
    mse_type = "analytical", n_in_sample = sum(!estimates$out_of_sample),
    n_out_of_sample = n_out_of_sample, warnings = warnings, error = NULL,
    emdi_fit = fit
  )
}

#' Fit the spatial Fay-Herriot model (SEBLUP)
#'
#' Spatial correlation among domains (CLAUDE.md section A5.5), via
#' `emdi::fh(correlation = "spatial", corMatrix = W)`. Auxiliaries are
#' treated as known constants, as in the standard model (section A5.1) --
#' **spatial and measurement-error auxiliaries are mutually exclusive**
#' (Invariant 2 below).
#'
#' **Invariant 2 -- the method space.** `emdi` itself refuses
#' `method = "me"` combined with `correlation = "spatial"` with an
#' explicit guard (verified in the feasibility spike, native and under
#' WASM: `docs/spatial-spike/WASM-RESULTS.md`, D3). This function enforces
#' the same rule *before* ever calling `emdi::fh()`, so the app surfaces
#' its own clear, translated, bilingual message rather than `emdi`'s raw
#' English-only error -- refusing legibly, not merely refusing.
#'
#' **Invariant 3 -- alignment by identifier, never position.** `spatial$W`
#' is re-keyed to the *current* `validated$data` domain order via
#' [align_weights_to_data()] at fit time, every time this function runs --
#' never assumed to already match. A weights matrix that cannot be
#' resolved to the current domain set (e.g. the uploaded data changed
#' after the spatial input was built) fails with a translated, actionable
#' message; one that is merely reordered is silently and correctly
#' realigned, never used positionally.
#'
#' **Out-of-sample handling (spike finding D4).** When out-of-sample
#' domains are present, `emdi::fh()` requires `corMatrix` sized to the
#' in-sample domain count, and the row order of `combined_data` and
#' `corMatrix` must agree -- both handled here via
#' [subset_weights_to_domains()] and an explicit in-sample-first reorder
#' of `combined_data`, matching the spike's own verified method exactly.
#' See [build_spatial_estimation_result()] for how the resulting
#' out-of-sample MSE gap (Invariant 1) is carried into the result.
#'
#' @param validated The validated data object from [validate_data()].
#'   Must have `valid == TRUE`.
#' @param spatial The validated spatial input from
#'   [validate_spatial_input()] (`R/utils_spatial.R`, Phase S1). Must have
#'   `valid == TRUE` and carry `W`/`w_domain_ids` keyed to `domain_id`.
#' @param variance_method Character, one of
#'   `sae_estimation_config$spatial_variance_methods` (`"reml"`/`"ml"`
#'   only -- narrower than the standard model's list, because `emdi`
#'   itself refuses the adjusted Li-Lahiri/Yoshimori-Lahiri variants for
#'   `correlation = "spatial"`; verified empirically, not assumed, see
#'   `sae_estimation_config`'s own documentation). Defaults to
#'   `sae_estimation_config$default_variance_method` (`"reml"`), the value
#'   exercised against the published-example reference.
#' @param progress_callback Optional function taking `(current, total)`.
#'   Accepted for interface uniformity with [fit_fh_standard()]/
#'   [fit_fh_me()]; unused in practice, since `mse_type = "analytical"` is
#'   fast (spike: ~3 s at 359 domains) and emits no per-domain progress
#'   messages to hook into, exactly like the standard model's own
#'   analytical branch.
#' @return The uniform result list documented at
#'   [build_spatial_estimation_result()] / [build_estimation_error()].
fit_fh_spatial <- function(validated, spatial = NULL,
                           variance_method = sae_estimation_config$default_variance_method,
                           progress_callback = NULL) {
  stopifnot(isTRUE(validated$valid))

  # Invariant 2: refuse the spatial+measurement-error combination legibly,
  # before emdi ever sees it.
  if (identical(validated$aux_mode, "survey")) {
    return(build_estimation_error(
      "fh_spatial",
      estimation_issue(
        rule = "fh_spatial_me_conflict", severity = "error",
        key = "The spatial model cannot be combined with measurement-error (survey) auxiliaries. Choose either the spatial model with census/register auxiliaries, or the measurement-error model without spatial correlation."
      )
    ))
  }

  if (is.null(spatial) || !isTRUE(spatial$valid)) {
    return(build_estimation_error(
      "fh_spatial",
      estimation_issue(
        rule = "fh_spatial_missing_input", severity = "error",
        key = "The spatial model requires a validated spatial weights matrix. Supply spatial input (coordinates or a precomputed weights matrix) on the Spatial input tab before running the spatial model."
      )
    ))
  }

  if (!variance_method %in% sae_estimation_config$spatial_variance_methods) {
    return(build_estimation_error(
      "fh_spatial",
      estimation_issue(
        rule = "fh_spatial_bad_variance_method", severity = "error",
        key = "\"%s\" is not a supported variance-estimation method for the spatial model.",
        params = list(variance_method)
      )
    ))
  }

  roles <- validated$roles
  combined_data <- validated$data
  combined_data[[".direct_var_transformed"]] <- validated$direct_var_values
  domain_ids <- as.character(combined_data[[roles$domain_id]])
  in_sample <- !validated$out_of_sample

  # Invariant 3: align by domain_id, never trust upload/build order.
  w_aligned <- tryCatch(
    align_weights_to_data(spatial$W, spatial$w_domain_ids, domain_ids),
    error = function(e) e
  )
  if (inherits(w_aligned, "error")) {
    return(build_estimation_error(
      "fh_spatial",
      estimation_issue(
        rule = "fh_spatial_w_alignment_failed", severity = "error",
        key = "The spatial weights matrix could not be matched to the current dataset (%s). Rebuild the spatial input on the Spatial input tab if the uploaded data has changed.",
        params = list(conditionMessage(w_aligned))
      )
    ))
  }

  if (any(!in_sample)) {
    in_ids <- domain_ids[in_sample]
    w_use <- tryCatch(
      subset_weights_to_domains(w_aligned, domain_ids, in_ids),
      error = function(e) e
    )
    if (inherits(w_use, "error")) {
      return(build_estimation_error(
        "fh_spatial",
        estimation_issue(
          rule = "fh_spatial_w_subset_failed", severity = "error",
          key = "The spatial weights matrix could not be restricted to the in-sample domains (%s). This usually means an in-sample domain's only neighbours are all out-of-sample; adjust the neighbour settings on the Spatial input tab or review the affected domain.",
          params = list(conditionMessage(w_use))
        )
      ))
    }
    # emdi requires in-sample rows first, out-of-sample rows after, matching
    # corMatrix's in-sample-only sizing -- the spike's own verified method.
    combined_data <- rbind(combined_data[in_sample, , drop = FALSE], combined_data[!in_sample, , drop = FALSE])
  } else {
    w_use <- w_aligned
  }

  rhs <- if (length(roles$auxiliaries) == 0) "1" else paste(roles$auxiliaries, collapse = " + ")
  fixed <- stats::as.formula(paste(roles$direct_est, "~", rhs))

  fit <- tryCatch(
    withCallingHandlers(
      {
        invisible(utils::capture.output(
          result <- emdi::fh(
            fixed = fixed, vardir = ".direct_var_transformed", combined_data = combined_data,
            domains = roles$domain_id, method = variance_method, correlation = "spatial",
            corMatrix = w_use, MSE = TRUE, mse_type = "analytical"
          )
        ))
        result
      },
      # emdi emits its informational notes (e.g. "model selection criteria
      # are only computed based on the in-sample domains") via message(),
      # not cat() -- same pattern as fit_fh_standard()/fit_fh_me().
      message = function(m) {
        if (!is.null(progress_callback)) {
          txt <- conditionMessage(m)
          domain_num <- regmatches(txt, regexpr("(?<=domain =)[0-9]+", txt, perl = TRUE))
          if (length(domain_num) == 1 && nzchar(domain_num)) {
            progress_callback(as.integer(domain_num), sum(in_sample))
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
      "fh_spatial",
      estimation_issue(
        rule = "fh_spatial_non_convergence", severity = "error",
        key = "The spatial Fay-Herriot model did not converge for this data and these settings. This can happen with too few domains, near-perfect collinearity among auxiliaries, extreme sampling variances, or a poorly specified neighbour structure. Check the spatial input and the data for these issues."
      )
    ))
  }

  build_spatial_estimation_result(fit, variance_method)
}

register_estimation_method("fh_spatial", "Spatial Fay-Herriot (SEBLUP, census/register auxiliaries)", fit_fh_spatial)
