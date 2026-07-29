#' Diagnostics configuration
#'
#' Single configuration object for the magic numbers used across the
#' diagnostic computations, per CLAUDE.md section A12.
#'
#' @format A list with `cv_threshold_publishable`/`cv_threshold_caution`
#'   (the CLAUDE.md section A7.9 quality-classification thresholds --
#'   suggested defaults, presented as adjustable, never authoritative),
#'   `bias_test_alpha` (the significance level for the bias diagnostic's
#'   slope-against-1 and intercept-against-0 tests),
#'   `bias_slope_practical_threshold`/`bias_intercept_practical_threshold`
#'   (a practical-significance guard alongside `bias_test_alpha` -- see
#'   [compute_bias_diagnostic()] for why a p-value alone is not sufficient
#'   here), `efficiency_gain_threshold`
#'   (the minimum median relative CV reduction, direct to model, below which
#'   section A7's "negligible efficiency gain" verdict trigger fires),
#'   `influence_flag_multiplier` (a domain's GLS Cook's-distance analog is
#'   flagged influential when it exceeds `multiplier / n`, the standard
#'   `4/n` rule of thumb generalised to a configurable multiplier), and
#'   `shapiro_min_n`/`shapiro_max_n` (R's own `shapiro.test()` sample-size
#'   bounds, kept here rather than hard-coded at the call site), and
#'   `divergence_flag_threshold` (Phase 6, CLAUDE.md section A8's
#'   flagged-domains panel: an in-sample domain is flagged for "large
#'   direct-versus-model divergence" when `abs(direct_est - model_est) /
#'   abs(direct_est)` exceeds this fraction -- kept in this single shared
#'   configuration object, not local to `R/fct_dashboard.R`, per section
#'   A12's "no hard-coded thresholds" rule).
sae_diagnostics_config <- list(
  cv_threshold_publishable = 0.20,
  cv_threshold_caution = 0.33,
  bias_test_alpha = 0.05,
  bias_slope_practical_threshold = 0.10,
  bias_intercept_practical_threshold = 0.05,
  efficiency_gain_threshold = 0.05,
  influence_flag_multiplier = 4,
  shapiro_min_n = 3L,
  shapiro_max_n = 5000L,
  divergence_flag_threshold = 0.25
)

#' Summarise a numeric vector for the data-summary section
#'
#' Deliberately not `summary()`: that returns a `summaryDefault`/`table`
#' object with print-formatting baked in, which is the wrong shape for a
#' report builder that needs plain numeric values to interpolate into
#' translated text and HTML tables.
#'
#' @param x Numeric vector.
#' @return A list: `min`, `q1`, `median`, `mean`, `q3`, `max`.
summarise_vec <- function(x) {
  x <- x[is.finite(x)]
  if (length(x) == 0) {
    return(list(min = NA_real_, q1 = NA_real_, median = NA_real_, mean = NA_real_, q3 = NA_real_, max = NA_real_))
  }
  list(
    min = min(x), q1 = unname(stats::quantile(x, 0.25)), median = stats::median(x),
    mean = mean(x), q3 = unname(stats::quantile(x, 0.75)), max = max(x)
  )
}

#' Data summary (CLAUDE.md section A7.2)
#'
#' @param validated The full validated data object from [validate_data()].
#' @return A list: `n_rows`, `n_in_sample`, `n_out_of_sample`,
#'   `direct_est_summary`, `direct_cv_summary` (each as [summarise_vec()]).
compute_data_summary <- function(validated) {
  roles <- validated$roles
  in_sample <- !validated$out_of_sample
  direct_est <- suppressWarnings(as.numeric(as.character(validated$data[[roles$direct_est]][in_sample])))
  direct_var <- validated$direct_var_values[in_sample]
  direct_cv <- sqrt(direct_var) / abs(direct_est)

  list(
    n_rows = nrow(validated$data),
    n_in_sample = validated$n_in_sample,
    n_out_of_sample = validated$n_out_of_sample,
    direct_est_summary = summarise_vec(direct_est),
    direct_cv_summary = summarise_vec(direct_cv)
  )
}

#' Model output (CLAUDE.md section A7.4)
#'
#' `fh_r2`/`adj_r2` come from `emdi`'s own `model_select` -- confirmed
#' empirically during Phase 5 development to be present, under exactly
#' these names, in both the standard and ME fit's `model_select` (unlike
#' the likelihood-based criteria Phase 4 found to be standard-mode-only,
#' `FH_R2` and `AdjR2` are computed for both, since they are moment-based
#' rather than likelihood-based).
#'
#' @param result The uniform estimation result from Phase 3.
#' @return A list: `coefficients`, `sigmau2`, `collapsed`, `fh_r2`, `adj_r2`.
compute_model_output <- function(result) {
  ms <- result$emdi_fit$model$model_select
  list(
    coefficients = result$coefficients,
    sigmau2 = result$sigmau2,
    collapsed = result$collapsed,
    fh_r2 = if (!is.null(ms$FH_R2)) ms$FH_R2 else NA_real_,
    adj_r2 = if (!is.null(ms$AdjR2)) ms$AdjR2 else NA_real_
  )
}

#' Extract the in-sample regression quantities shared by several diagnostics
#'
#' The single place that reconstructs `direct`, the regression fitted value
#' (`fit$model$fitted`, confirmed in Phase 4 development to be exactly
#' `X %*% beta`, not the EBLUP), `vardir`, `sigmau2`, and the design matrix
#' `X`, all in the same in-sample row order. `fit$model$gamma$Gamma` is
#' **not** subset to in-sample domains by `emdi` -- in ME mode with
#' out-of-sample domains present it is the full-length table (confirmed
#' empirically: length `m`, versus `fit$model$random_effects` at
#' length `n_in_sample`), so it is matched onto `domain_id` via
#' `fit$model$gamma$Domain` rather than assumed to share row order or
#' length with `random_effects`. Getting this wrong does not error; it
#' silently recycles `gamma` against `random_effects`, producing wrong
#' `stud_random_effects` values -- exactly the failure mode CLAUDE.md
#' Principle 1 exists to prevent. The identity `random_effects == gamma *
#' (direct - fitted)` holding to machine precision after this matching
#' is the empirical check that the alignment is correct.
#'
#' **Standardised residuals and standardised random effects are the same
#' quantity here.** For every domain, `random_effects_i == gamma_i *
#' raw_resid_i` exactly (the standard FH/EBLUP formula: the random-effect
#' prediction is a domain-specific rescaling of the residual). Standardising
#' each by its own theoretical variance --
#' `raw_resid_i / sqrt(vardir_i + sigmau2)` for the residual, and
#' `random_effects_i / sqrt(sigmau2 * gamma_i)` for the random effect --
#' collapses to the identical value algebraically: both reduce to
#' `raw_resid_i * sqrt(gamma_i / sigmau2)`. This was verified numerically
#' during Phase 5 development, not merely derived. CLAUDE.md section A7
#' asks for both as separate checks; in this model's one-observation-per-
#' domain structure they are mathematically the same check under two
#' labels, not two independent sources of evidence -- recorded in
#' `docs/METHODS.md`, not hidden.
#'
#' Also: `emdi`'s own `model$std_real_residuals` is **not reliably
#' unit-variance in ME mode** (empirically SD ~0.39 on a real fit, versus
#' ~1.01 in standard mode) -- whatever it represents there, it is not a
#' properly standardised residual comparable to a theoretical N(0,1), so
#' it is not used here. `raw_resid_i / sqrt(vardir_i + sigmau2)` is
#' computed identically in both modes instead. In ME mode this is still an
#' approximation (the Ybarra-Lohr fit's true residual variance structure
#' additionally reflects the auxiliary measurement-error correction, which
#' this formula does not model), so ME-mode normality checks are
#' indicative rather than exact -- see `docs/METHODS.md`.
#'
#' @param result The uniform estimation result from Phase 3.
#' @return A list: `domain_id`, `direct`, `fitted`, `vardir`, `sigmau2`,
#'   `raw_resid`, `stud_resid`, `gamma`, `random_effects`,
#'   `stud_random_effects`, `X` (design matrix, intercept first).
extract_in_sample_fit_quantities <- function(result) {
  fit <- result$emdi_fit
  response_var <- as.character(fit$fixed[[2]])
  combined <- fit$framework$combined_data
  in_sample_rows <- !is.na(combined[[response_var]])

  direct <- as.numeric(combined[[response_var]][in_sample_rows])
  fitted_vals <- as.numeric(fit$model$fitted)
  vardir <- fit$framework$vardir
  sigmau2 <- fit$model$variance
  raw_resid <- direct - fitted_vals
  stud_resid <- raw_resid / sqrt(vardir + sigmau2)

  domain_id <- as.character(combined[[fit$framework$domains]][in_sample_rows])
  gamma_table <- fit$model$gamma
  gamma <- as.numeric(gamma_table$Gamma[match(domain_id, as.character(gamma_table$Domain))])
  random_effects <- as.numeric(fit$model$random_effects)
  stud_random_effects <- random_effects / sqrt(sigmau2 * gamma)

  aux_terms <- setdiff(result$coefficients$term, "(Intercept)")
  X <- as.matrix(cbind(`(Intercept)` = 1, combined[in_sample_rows, aux_terms, drop = FALSE])) # nolint: object_name_linter. Standard design-matrix notation, matching R/fct_diagnostics.R's own leverage/hat-matrix documentation.
  storage.mode(X) <- "double" # nolint: object_name_linter.

  list(
    domain_id = domain_id,
    direct = direct, fitted = fitted_vals, vardir = vardir, sigmau2 = sigmau2,
    raw_resid = raw_resid, stud_resid = stud_resid,
    gamma = gamma, random_effects = random_effects, stud_random_effects = stud_random_effects,
    X = X
  )
}

#' Leverage and a Cook's-distance analog for the FH GLS fit
#'
#' `emdi` exposes no influence measure of its own, and there is no
#' published, off-the-shelf "Cook's distance for a Fay-Herriot model"
#' formula to reproduce -- CLAUDE.md section A7 itself permits "Cook's
#' distance or an equivalent influence measure" for exactly this reason.
#' This computes the standard weighted-least-squares generalisation:
#' `H = X (X'WX)^-1 X'W` with `W = diag(1 / (vardir + sigmau2))` (the FH
#' model's own GLS weights), leverage `h_ii = H_ii`, and the classical
#' Cook's-distance formula `D_i = (stud_resid_i^2 / p) * h_ii / (1-h_ii)^2`
#' applied to those GLS quantities. Verified empirically during Phase 5
#' development on `emdi`'s own `eusilcA_smpAgg` example: leverage values
#' sum to exactly `p` (the number of parameters, the standard sanity check
#' for any hat matrix), and injecting an artificial outlier into one
#' domain's direct estimate correctly makes that domain rank first by `D`
#' out of 94, at roughly 900 times the median `D`.
#'
#' @param q A list as returned by [extract_in_sample_fit_quantities()].
#' @param config List as [sae_diagnostics_config].
#' @return A list: `leverage`, `cooks_d`, `threshold`, `flagged` (logical).
compute_influence <- function(q, config = sae_diagnostics_config) {
  n <- length(q$direct)
  p <- ncol(q$X)
  w <- 1 / (q$vardir + q$sigmau2)
  wx <- q$X * w
  xtwx_inv <- tryCatch(solve(t(q$X) %*% wx), error = function(e) NULL)

  if (is.null(xtwx_inv)) {
    return(list(leverage = rep(NA_real_, n), cooks_d = rep(NA_real_, n), threshold = NA_real_, flagged = rep(FALSE, n)))
  }

  h <- q$X %*% xtwx_inv %*% t(wx)
  h_ii <- diag(h)
  cooks_d <- (q$stud_resid^2 / p) * (h_ii / (1 - h_ii)^2)
  threshold <- config$influence_flag_multiplier / n

  list(leverage = h_ii, cooks_d = cooks_d, threshold = threshold, flagged = !is.na(cooks_d) & cooks_d > threshold)
}

#' Model diagnostics (CLAUDE.md section A7.5)
#'
#' @param result The uniform estimation result from Phase 3.
#' @param config List as [sae_diagnostics_config].
#' @return A list: `domain_id`, `fitted`, `stud_resid`, `stud_random_effects`,
#'   `shapiro_resid_stat`/`shapiro_resid_p`,
#'   `shapiro_random_effects_stat`/`shapiro_random_effects_p` (`NA` outside
#'   `shapiro.test()`'s valid sample-size range), `leverage`, `cooks_d`,
#'   `influence_threshold`, `influential_domains` (character vector of
#'   flagged domain ids).
compute_model_diagnostics <- function(result, config = sae_diagnostics_config) {
  q <- extract_in_sample_fit_quantities(result)
  n <- length(q$direct)
  can_test <- n >= config$shapiro_min_n && n <= config$shapiro_max_n

  resid_sw <- if (can_test) tryCatch(stats::shapiro.test(q$stud_resid), error = function(e) NULL) else NULL
  re_sw <- if (can_test) tryCatch(stats::shapiro.test(q$stud_random_effects), error = function(e) NULL) else NULL
  influence <- compute_influence(q, config)

  list(
    domain_id = q$domain_id, fitted = q$fitted,
    stud_resid = q$stud_resid, stud_random_effects = q$stud_random_effects,
    shapiro_resid_stat = if (!is.null(resid_sw)) unname(resid_sw$statistic) else NA_real_,
    shapiro_resid_p = if (!is.null(resid_sw)) resid_sw$p.value else NA_real_,
    shapiro_random_effects_stat = if (!is.null(re_sw)) unname(re_sw$statistic) else NA_real_,
    shapiro_random_effects_p = if (!is.null(re_sw)) re_sw$p.value else NA_real_,
    leverage = influence$leverage, cooks_d = influence$cooks_d,
    influence_threshold = influence$threshold,
    influential_domains = q$domain_id[influence$flagged]
  )
}

#' The bias diagnostic (CLAUDE.md section A7.6)
#'
#' The standard SAE check: regress direct estimates on model estimates
#' (in-sample domains only) and test the slope against 1 and the intercept
#' against 0.
#'
#' **A p-value alone is not sufficient to decide `passes`.** Verified
#' empirically during Phase 5 development: a deliberately well-behaved
#' synthetic fixture (large between-domain variance relative to sampling
#' variance, so the EBLUP tracks the direct estimate closely) produced a
#' slope of `1.0047` -- indistinguishable from 1 in any practical sense --
#' that was nonetheless statistically significant (`p = 0.018`) purely
#' because a very well-fitting model also has a very small standard error,
#' making even a trivial deviation "significant." Using raw significance
#' alone as `compute_report_verdict()`'s bias-fail trigger would make the
#' verdict cry wolf on models that are, in every practical sense, fine --
#' precisely the kind of misleading signal this phase exists to prevent,
#' just inverted (false alarm rather than buried failure). `slope_ok`/
#' `intercept_ok` therefore require **both** statistical significance
#' (`config$bias_test_alpha`) **and** a practically meaningful deviation
#' (`config$bias_slope_practical_threshold`, an absolute distance from 1;
#' `config$bias_intercept_practical_threshold`, a fraction of the mean
#' in-sample `|direct_est|`, since the intercept's raw units depend on the
#' response's scale) before the diagnostic counts as failed.
#'
#' @param result The uniform estimation result from Phase 3.
#' @param config List as [sae_diagnostics_config].
#' @return A list: `n`, `slope`, `slope_se`, `slope_p`, `slope_ok`,
#'   `intercept`, `intercept_se`, `intercept_p`, `intercept_ok`, `passes`,
#'   `direct`, `model_est` (the raw in-sample vectors, for the scatter plot).
compute_bias_diagnostic <- function(result, config = sae_diagnostics_config) {
  est <- result$estimates
  in_sample <- !est$out_of_sample
  direct <- est$direct_est[in_sample]
  model_est <- est$model_est[in_sample]

  fit_lm <- stats::lm(direct ~ model_est)
  s <- summary(fit_lm)
  intercept_est <- unname(stats::coef(fit_lm)[1])
  slope_est <- unname(stats::coef(fit_lm)[2])
  intercept_se <- s$coefficients[1, "Std. Error"]
  slope_se <- s$coefficients[2, "Std. Error"]
  df <- fit_lm$df.residual

  slope_t <- (slope_est - 1) / slope_se
  slope_p <- 2 * stats::pt(-abs(slope_t), df)
  intercept_t <- (intercept_est - 0) / intercept_se
  intercept_p <- 2 * stats::pt(-abs(intercept_t), df)

  slope_significant <- slope_p < config$bias_test_alpha
  slope_material <- abs(slope_est - 1) > config$bias_slope_practical_threshold
  slope_ok <- !(slope_significant && slope_material)

  intercept_significant <- intercept_p < config$bias_test_alpha
  intercept_material <- abs(intercept_est) > config$bias_intercept_practical_threshold * mean(abs(direct))
  intercept_ok <- !(intercept_significant && intercept_material)

  list(
    n = length(direct),
    slope = slope_est, slope_se = slope_se, slope_p = slope_p, slope_ok = slope_ok,
    intercept = intercept_est, intercept_se = intercept_se, intercept_p = intercept_p, intercept_ok = intercept_ok,
    passes = slope_ok && intercept_ok,
    direct = direct, model_est = model_est
  )
}

#' The efficiency diagnostic (CLAUDE.md section A7.7)
#'
#' CV comparison per in-sample domain and in aggregate, the RRMSE
#' comparison (aggregate relative root MSE, `sqrt(mean(MSE)) / mean(|est|)`,
#' for direct and model estimation), and the percentage CV reduction.
#' `median_cv_reduction` is the second input to [compute_report_verdict()]
#' -- median rather than mean, so one or two dramatically-improved domains
#' cannot mask a model that is not actually helping most domains.
#'
#' @param result The uniform estimation result from Phase 3.
#' @return A list: `domain_id`, `direct_cv`, `model_cv`, `cv_reduction` (per
#'   domain, `(direct_cv - model_cv) / direct_cv`), `mean_cv_reduction`,
#'   `median_cv_reduction`, `direct_rrmse`, `model_rrmse`, `rrmse_reduction`.
compute_efficiency_diagnostic <- function(result) {
  est <- result$estimates
  in_sample <- !est$out_of_sample

  direct_cv <- est$direct_cv[in_sample]
  model_cv <- est$model_cv[in_sample]
  cv_reduction <- (direct_cv - model_cv) / direct_cv

  direct_rrmse <- sqrt(mean(est$direct_mse[in_sample])) / mean(abs(est$direct_est[in_sample]))
  model_rrmse <- sqrt(mean(est$model_mse[in_sample])) / mean(abs(est$model_est[in_sample]))

  list(
    domain_id = est$domain_id[in_sample], direct_cv = direct_cv, model_cv = model_cv,
    cv_reduction = cv_reduction,
    mean_cv_reduction = mean(cv_reduction), median_cv_reduction = stats::median(cv_reduction),
    direct_rrmse = direct_rrmse, model_rrmse = model_rrmse,
    rrmse_reduction = (direct_rrmse - model_rrmse) / direct_rrmse
  )
}

#' Shrinkage behaviour by domain sample size (CLAUDE.md section A7.8)
#'
#' The single most useful teaching plot in the report: model estimates
#' shrink towards the regression prediction more for domains with smaller
#' achieved sample size. `n_domain` is `NA` throughout when the optional
#' `n_domain` role (CLAUDE.md section A4) was not mapped -- the report
#' must degrade to omitting this plot rather than fail.
#'
#' @param result The uniform estimation result from Phase 3.
#' @param validated The full validated data object.
#' @return A data frame: `domain_id`, `n_domain`, `direct_est`, `model_est`.
compute_shrinkage_data <- function(result, validated) {
  est <- result$estimates
  in_sample <- !est$out_of_sample
  n_domain_col <- validated$roles$n_domain

  n_domain <- if (!is.null(n_domain_col) && !is.na(n_domain_col)) {
    raw <- suppressWarnings(as.numeric(as.character(validated$data[[n_domain_col]])))
    raw[match(est$domain_id[in_sample], as.character(validated$data[[validated$roles$domain_id]]))]
  } else {
    rep(NA_real_, sum(in_sample))
  }

  data.frame(
    domain_id = est$domain_id[in_sample], n_domain = n_domain,
    direct_est = est$direct_est[in_sample], model_est = est$model_est[in_sample],
    stringsAsFactors = FALSE
  )
}

#' Quality classification (CLAUDE.md section A7.9)
#'
#' Every domain, in-sample or out-of-sample, is classified against the
#' configurable CV thresholds -- out-of-sample domains still carry a
#' quality class (their synthetic estimate's CV), alongside the
#' `out_of_sample` flag required at every point of display by section A4.
#'
#' @param result The uniform estimation result from Phase 3.
#' @param config List as [sae_diagnostics_config].
#' @return A data frame: `domain_id`, `model_cv`, `out_of_sample`,
#'   `quality_class` (one of `"quality_publishable"`, `"quality_caution"`,
#'   `"quality_not_recommended"`, `"quality_unknown"` -- i18n keys, not
#'   display text).
classify_quality <- function(result, config = sae_diagnostics_config) {
  est <- result$estimates
  cv <- est$model_cv
  quality_class <- ifelse(
    is.na(cv), "quality_unknown",
    ifelse(cv <= config$cv_threshold_publishable, "quality_publishable",
      ifelse(cv <= config$cv_threshold_caution, "quality_caution", "quality_not_recommended")
    )
  )
  data.frame(
    domain_id = est$domain_id, model_cv = cv, out_of_sample = est$out_of_sample,
    quality_class = quality_class, stringsAsFactors = FALSE
  )
}

#' The report verdict (CLAUDE.md section A7, "Non-negotiable")
#'
#' The single function whose result governs the report's structure. If the
#' bias diagnostic fails, or the efficiency gain is negligible (median
#' in-sample CV reduction below `config$efficiency_gain_threshold`),
#' `leads_with_failure` is `TRUE`, and [build_report()]/`mod_report.R` must
#' place this verdict's failure statement as the first substantive content
#' of the rendered report, before run metadata or any other section. This
#' is a distinct, independently-tested function precisely so that "the
#' report happens to include a warning somewhere" and "the report is
#' structurally forced to lead with the warning" are not the same claim,
#' and testing only the former cannot pass for the latter.
#'
#' @param bias_diagnostic Result of [compute_bias_diagnostic()].
#' @param efficiency_diagnostic Result of [compute_efficiency_diagnostic()].
#' @param config List as [sae_diagnostics_config].
#' @return A list: `bias_fails`, `efficiency_negligible`,
#'   `leads_with_failure` (logical, `TRUE` if either), `reasons`
#'   (character vector of i18n keys, zero or more of
#'   `"verdict_bias_failed"`, `"verdict_efficiency_negligible"`).
compute_report_verdict <- function(bias_diagnostic, efficiency_diagnostic, config = sae_diagnostics_config) {
  bias_fails <- !bias_diagnostic$passes
  efficiency_negligible <- efficiency_diagnostic$median_cv_reduction < config$efficiency_gain_threshold

  reasons <- c(
    if (bias_fails) "verdict_bias_failed",
    if (efficiency_negligible) "verdict_efficiency_negligible"
  )

  list(
    bias_fails = bias_fails, efficiency_negligible = efficiency_negligible,
    leads_with_failure = bias_fails || efficiency_negligible,
    reasons = reasons
  )
}

#' Run every diagnostic computation (orchestrator)
#'
#' The single entry point `R/fct_report.R` and `mod_diagnostics.R` call.
#' Every diagnostic in CLAUDE.md section A7 except run metadata (file name,
#' hash, date, application version -- not a statistical computation, and
#' not derivable from `result`/`validated` alone) and the selection path
#' (already a structured object from Phase 4's `select_auxiliaries()`).
#'
#' @param result The uniform estimation result from Phase 3. Must have
#'   `converged == TRUE`.
#' @param validated The full validated data object from Phase 2.
#' @param config List as [sae_diagnostics_config].
#' @return A list: `data_summary`, `model_output`, `model_diagnostics`,
#'   `bias_diagnostic`, `efficiency_diagnostic`, `shrinkage_data`,
#'   `quality`, `verdict`, `warnings` (carried through from `result`).
run_diagnostics <- function(result, validated, config = sae_diagnostics_config) {
  stopifnot(isTRUE(result$converged))

  bias_diagnostic <- compute_bias_diagnostic(result, config)
  efficiency_diagnostic <- compute_efficiency_diagnostic(result)

  list(
    data_summary = compute_data_summary(validated),
    model_output = compute_model_output(result),
    model_diagnostics = compute_model_diagnostics(result, config),
    bias_diagnostic = bias_diagnostic,
    efficiency_diagnostic = efficiency_diagnostic,
    shrinkage_data = compute_shrinkage_data(result, validated),
    quality = classify_quality(result, config),
    verdict = compute_report_verdict(bias_diagnostic, efficiency_diagnostic, config),
    warnings = result$warnings
  )
}
