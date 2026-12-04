#' Estimation configuration
#'
#' Single configuration object for the magic numbers used across the
#' estimation core, per CLAUDE.md section A12.
#'
#' @format A list with `sigmau2_collapse_ratio` (the threshold, applied to
#'   `sigmau2 / mean(in-sample vardir)`, below which the fitted random-effect
#'   variance is treated as a boundary/near-zero collapse to a synthetic
#'   regression estimator per section A5.1 -- expressed as a ratio rather
#'   than an absolute value because `sigmau2`'s raw scale depends entirely
#'   on the response variable's units), `standard_variance_methods` (the
#'   `emdi::fh()` `method` values exposed for the standard model per A5.1,
#'   excluding the robust variants A5.4 puts out of scope for v1),
#'   `spatial_variance_methods` (the subset `emdi::fh()` actually accepts
#'   when `correlation = "spatial"` -- verified empirically, Phase S2,
#'   `docs/SEBLUP-PLAN.md`: `emdi` refuses the adjusted Li-Lahiri/
#'   Yoshimori-Lahiri variants (`amrl`/`ampl`/`amrl_yl`/`ampl_yl`) for the
#'   spatial model with an explicit guard -- *"For the adjusted variance
#'   estimation methods, it is not possible to incorporate a correlation
#'   structure... only 'reml' and 'ml' variance estimation methods are
#'   allowed"* -- so this is deliberately a narrower list than
#'   `standard_variance_methods`, not an oversight), and
#'   `default_variance_method`.
sae_estimation_config <- list(
  sigmau2_collapse_ratio = 1e-4,
  standard_variance_methods = c("reml", "ml", "amrl", "ampl", "amrl_yl", "ampl_yl"),
  spatial_variance_methods = c("reml", "ml"),
  default_variance_method = "reml"
)

#' Estimation method registry (CLAUDE.md section A5.4)
#'
#' A mutable environment holding one entry per registered estimation
#' method, keyed by a short machine identifier (e.g. `"fh_standard"`,
#' `"fh_me"`). `fct_fh.R` and `fct_fh_me.R` each register themselves as a
#' side effect of being sourced (see [register_estimation_method()]).
#' Adding a further method later -- spatial FH, robust FH, and so on, all
#' explicitly out of scope for v1 per A5.4 -- means registering it here and
#' implementing its `fit` function to the same input/output contract, not
#' rewriting `mod_estimate.R` or any other part of the pipeline.
.estimation_registry <- new.env(parent = emptyenv())

#' Register an estimation method
#'
#' @param key Character. Unique machine identifier, e.g. `"fh_standard"`.
#' @param label_key Character. i18n translation key naming the method for
#'   display.
#' @param fit_fn Function with the uniform signature
#'   `function(validated, ...)`, returning the uniform result list
#'   documented at [fit_fh_standard()].
#' @return Invisibly `NULL`. Called for its side effect.
register_estimation_method <- function(key, label_key, fit_fn) {
  assign(key, list(key = key, label_key = label_key, fit = fit_fn), envir = .estimation_registry)
  invisible(NULL)
}

#' Retrieve a registered estimation method by key
#'
#' @param key Character.
#' @return A list with `key`, `label_key`, `fit`.
get_estimation_method <- function(key) {
  if (!exists(key, envir = .estimation_registry, inherits = FALSE)) {
    stop(sprintf("No estimation method registered under key '%s'.", key), call. = FALSE)
  }
  get(key, envir = .estimation_registry, inherits = FALSE)
}

#' List every registered estimation method
#'
#' @return A named list of registry entries.
list_estimation_methods <- function() {
  mget(ls(.estimation_registry), envir = .estimation_registry)
}

#' Build the uniform result for a successful fit
#'
#' Shared by [fit_fh_standard()] and [fit_fh_me()] so both estimation
#' methods produce exactly the same result shape from exactly the same
#' post-processing logic (CLAUDE.md section A5.4: "same shape of input
#' contract, same shape of return object") -- duplicating this logic
#' per-method would risk the two implementations silently drifting apart.
#'
#' Joins `estimators()`'s per-domain estimate/MSE/CV table to the raw
#' fit's own `Out` (out-of-sample) flag **by domain name**, not row
#' position, even though the two are empirically always the same order;
#' the cost of the explicit join is negligible and it removes any
#' possibility of a silent misalignment.
#'
#' @param fit An `emdi`-class object returned by `emdi::fh()`.
#' @param method_key Character, e.g. `"fh_standard"` or `"fh_me"`.
#' @param variance_method Character, the `method` argument `fh()` was
#'   called with.
#' @param mse_type Character, the `mse_type` argument `fh()` was called
#'   with.
#' @param config List as [sae_estimation_config].
#' @return The uniform result list: `method`, `converged`, `collapsed`,
#'   `sigmau2`, `coefficients` (data frame: `term`, `estimate`,
#'   `std_error`, `t_value`, `p_value`), `estimates` (data frame:
#'   `domain_id`, `direct_est`, `direct_mse`, `direct_cv`, `model_est`,
#'   `model_mse`, `model_cv`, `out_of_sample`), `variance_method`,
#'   `mse_type`, `n_in_sample`, `n_out_of_sample`, `warnings` (list of
#'   issue objects), `error` (`NULL` on success), `emdi_fit` (the raw
#'   `emdi` object, retained for later phases' diagnostics).
build_estimation_result <- function(fit, method_key, variance_method, mse_type, config = sae_estimation_config) {
  est <- emdi::estimators(fit, indicator = "all", MSE = TRUE, CV = TRUE)$ind
  out_flag <- fit$ind[, c("Domain", "Out")]
  merged <- merge(est, out_flag, by = "Domain", sort = FALSE)
  merged <- merged[match(as.character(fit$ind$Domain), as.character(merged$Domain)), ]

  estimates <- data.frame(
    domain_id = as.character(merged$Domain),
    direct_est = merged$Direct,
    direct_mse = merged$Direct_MSE,
    direct_cv = merged$Direct_CV,
    model_est = merged$FH,
    model_mse = merged$FH_MSE,
    model_cv = merged$FH_CV,
    out_of_sample = merged$Out == 1,
    stringsAsFactors = FALSE
  )

  sigmau2 <- fit$model$variance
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

  list(
    method = method_key, converged = TRUE, collapsed = collapsed, sigmau2 = sigmau2,
    coefficients = coefficients, estimates = estimates, variance_method = variance_method,
    mse_type = mse_type, n_in_sample = sum(!estimates$out_of_sample),
    n_out_of_sample = sum(estimates$out_of_sample), warnings = warnings, error = NULL,
    emdi_fit = fit
  )
}

#' Build the uniform result for a failed fit
#'
#' @param method_key Character, e.g. `"fh_standard"` or `"fh_me"`.
#' @param issue An issue object as [estimation_issue()], describing the
#'   failure. Rendered via [format_issue()], exactly like an intake
#'   validation error.
#' @return The uniform result list, with `converged = FALSE`, `error` set,
#'   and every other field `NULL`/`NA` as appropriate.
build_estimation_error <- function(method_key, issue) {
  list(
    method = method_key, converged = FALSE, collapsed = NA, sigmau2 = NA_real_,
    coefficients = NULL, estimates = NULL, variance_method = NA_character_,
    mse_type = NA_character_, n_in_sample = NA_integer_, n_out_of_sample = NA_integer_,
    warnings = list(), error = issue, emdi_fit = NULL
  )
}

#' Build one translated issue object
#'
#' Matches the `key`/`params` shape used throughout `R/utils_validate.R` and
#' `R/utils_parse.R`, so [format_issue()] renders estimation failures and
#' warnings identically to intake validation issues.
#'
#' @param rule Character. Machine identifier for the issue.
#' @param severity Character, `"error"` or `"warning"`.
#' @param key Character. i18n translation template.
#' @param params List of values to `sprintf()` into the translated template.
#' @return A list: `rule`, `severity`, `key`, `params`.
estimation_issue <- function(rule, severity, key, params = list()) {
  list(rule = rule, severity = severity, key = key, params = params)
}

#' Resolve which registered estimation method a method-choice combination
#' maps to, and whether the combination is blocked (Phase S3, CLAUDE.md
#' section A5.5, Invariant 2)
#'
#' Centralises the spatial + measurement-error refusal as a single function
#' shared by `mod_method.R` (which shows the block immediately, in the UI
#' layer, as soon as the conflicting pair is selected), `mod_selection.R`,
#' and `mod_estimate.R` (which must refuse to even attempt a run rather than
#' merely display whatever error [fit_fh_spatial()] eventually raises) --
#' three separate ad-hoc checks could silently drift apart; this cannot.
#' [fit_fh_spatial()] enforces the identical rule again at fit time and is
#' deliberately left in place: the UI-layer block is defence in depth, per
#' CLAUDE.md's Principle 1, not a replacement for the estimator's own
#' guard -- a caller that reaches `fit_fh_spatial()` some other way (a
#' future API, a test) must still be refused.
#'
#' The `key`/`rule` text below is copied verbatim from
#' [fit_fh_spatial()]'s own `fh_spatial_me_conflict` issue, so the two
#' surfaces share a single translation entry rather than risking two
#' near-identical strings drifting apart in `inst/i18n/translations.json`.
#'
#' @param aux_mode Character, `"census"` or `"survey"` (from `mod_method`'s
#'   result / `validated()$aux_mode`).
#' @param correlation Character, `"no"` or `"spatial"` (from `mod_method`'s
#'   result).
#' @return A list: `blocked` (logical), `method_key` (one of
#'   `"fh_standard"`/`"fh_me"`/`"fh_spatial"`, or `NA_character_` when
#'   `blocked`), `issue` (the shared translated issue object, or `NULL`
#'   when not blocked).
resolve_method_key <- function(aux_mode, correlation) {
  is_survey <- identical(aux_mode, "survey")
  is_spatial <- identical(correlation, "spatial")

  if (is_survey && is_spatial) {
    return(list(
      blocked = TRUE, method_key = NA_character_,
      issue = estimation_issue(
        rule = "fh_spatial_me_conflict", severity = "error",
        key = "The spatial model cannot be combined with measurement-error (survey) auxiliaries. Choose either the spatial model with census/register auxiliaries, or the measurement-error model without spatial correlation."
      )
    ))
  }

  method_key <- if (is_survey) "fh_me" else if (is_spatial) "fh_spatial" else "fh_standard"
  list(blocked = FALSE, method_key = method_key, issue = NULL)
}
