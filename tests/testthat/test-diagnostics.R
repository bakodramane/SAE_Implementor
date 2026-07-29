# Correctness tests for R/fct_diagnostics.R (CLAUDE.md section A7).
#
# "The report is accurate" means every individual number is computed
# correctly. "The report is honest" means the structure cannot let a
# correct-but-damning finding sit quietly while the summary reads as an
# implicit endorsement -- a property of compute_report_verdict() and, in
# test-report.R, of the rendered document's own ordering. This file proves
# accuracy: every diagnostic here is checked against an independently
# recomputed expected value, not merely "it ran without error."

data("eusilcA_smpAgg", package = "emdi", envir = environment())

mk_validated <- function(d, auxiliaries, domain_id = "domain_id", direct_est = "direct_est",
                         direct_var = "direct_var", n_domain = NA_character_) {
  list(
    data = d,
    roles = list(domain_id = domain_id, direct_est = direct_est, direct_var = direct_var,
                 n_domain = n_domain, auxiliaries = auxiliaries),
    direct_var_input = "variance", direct_var_values = d[[direct_var]],
    aux_mode = "census", aux_variance_map = NULL,
    out_of_sample = is.na(d[[direct_est]]), n_in_sample = sum(!is.na(d[[direct_est]])),
    n_out_of_sample = sum(is.na(d[[direct_est]])),
    errors = list(), warnings = list(), valid = TRUE
  )
}

# A model with a real, well-behaved relationship: strong true coefficient,
# between-domain variance large enough relative to sampling variance to
# give a genuine (~20%) efficiency gain, but not so large that the
# direct-on-model reverse-regression slope drifts past the bias
# diagnostic's practical-significance threshold. Parameters verified
# empirically during Phase 5 development (not guessed): this exact
# seed/sd combination gives passes == TRUE with a clear efficiency gain,
# which is the discriminating case this phase's tests must exercise --
# a verdict function that always warns would trivially "pass" a suite
# that only ever tested bad models.
mk_good_model_fixture <- function() {
  set.seed(7)
  m <- 60
  domain_id <- sprintf("D%02d", 1:m)
  x <- stats::rnorm(m, 100, 20)
  u <- stats::rnorm(m, 0, 15)
  e <- stats::rnorm(m, 0, 10)
  direct_est <- 10 + 2 * x + u + e
  direct_var <- rep(100, m)
  d <- data.frame(domain_id = domain_id, direct_est = direct_est, direct_var = direct_var, x = x,
                  n_domain = sample(15:60, m, replace = TRUE), stringsAsFactors = FALSE)
  mk_validated(d, "x", n_domain = "n_domain")
}

# A model with no real relationship between the response and its only
# auxiliary: the bias diagnostic and the efficiency diagnostic must both
# fail, and independently -- this is what proves compute_report_verdict()
# discriminates rather than always firing for one reason or the other.
mk_bad_model_fixture <- function() {
  set.seed(99)
  d <- eusilcA_smpAgg
  d$Noise <- stats::rnorm(nrow(d), 0, 1)
  mk_validated(d, "Noise", domain_id = "Domain", direct_est = "Mean", direct_var = "Var_Mean")
}

fit_of <- function(validated) {
  r <- fit_fh_standard(validated)
  stopifnot(isTRUE(r$converged))
  r
}

# ---- compute_data_summary ---------------------------------------------------

test_that("compute_data_summary matches an independent recomputation", {
  validated <- mk_good_model_fixture()
  s <- compute_data_summary(validated)

  expect_equal(s$n_rows, 60)
  expect_equal(s$n_in_sample, 60)
  expect_equal(s$n_out_of_sample, 0)

  expected_direct_cv <- sqrt(validated$direct_var_values) / abs(validated$data$direct_est)
  expect_equal(s$direct_cv_summary$mean, mean(expected_direct_cv), tolerance = 1e-10)
  expect_equal(s$direct_cv_summary$median, stats::median(expected_direct_cv), tolerance = 1e-10)
  expect_equal(s$direct_est_summary$mean, mean(validated$data$direct_est), tolerance = 1e-10)
})

# ---- compute_bias_diagnostic -----------------------------------------------

test_that("compute_bias_diagnostic's slope/intercept match an independently fit lm()", {
  validated <- mk_good_model_fixture()
  result <- fit_of(validated)
  bd <- compute_bias_diagnostic(result)

  in_sample <- !result$estimates$out_of_sample
  independent_fit <- stats::lm(
    result$estimates$direct_est[in_sample] ~ result$estimates$model_est[in_sample]
  )
  expect_equal(bd$slope, unname(stats::coef(independent_fit)[2]), tolerance = 1e-10)
  expect_equal(bd$intercept, unname(stats::coef(independent_fit)[1]), tolerance = 1e-10)
})

test_that("bias diagnostic passes on a well-behaved model despite a technically-significant, practically trivial slope deviation", {
  validated <- mk_good_model_fixture()
  result <- fit_of(validated)
  bd <- compute_bias_diagnostic(result)

  expect_lt(abs(bd$slope - 1), 0.10)
  expect_true(bd$passes)
})

test_that("bias diagnostic fails on a model with no real predictive relationship", {
  validated <- mk_bad_model_fixture()
  result <- fit_of(validated)
  bd <- compute_bias_diagnostic(result)

  expect_false(bd$passes)
  expect_gt(abs(bd$slope - 1), 0.10)
})

test_that("the practical-significance guard actually gates on both significance and magnitude", {
  # A slope near 1 with a p-value below alpha must still pass (the
  # regression here reproduces the empirically-found false-positive case:
  # tiny standard errors from a very tight fit flagging a trivial deviation).
  config <- sae_diagnostics_config
  config$bias_test_alpha <- 1 # force "significant" regardless of the data
  validated <- mk_good_model_fixture()
  result <- fit_of(validated)
  bd <- compute_bias_diagnostic(result, config)
  expect_true(bd$slope_p < config$bias_test_alpha) # always true since alpha = 1
  expect_true(bd$passes) # still passes: the deviation is not practically material
})

# ---- compute_efficiency_diagnostic -----------------------------------------

test_that("compute_efficiency_diagnostic's CV reduction matches an independent recomputation", {
  validated <- mk_good_model_fixture()
  result <- fit_of(validated)
  ed <- compute_efficiency_diagnostic(result)

  in_sample <- !result$estimates$out_of_sample
  expected_reduction <- (result$estimates$direct_cv[in_sample] - result$estimates$model_cv[in_sample]) /
    result$estimates$direct_cv[in_sample]
  expect_equal(ed$cv_reduction, expected_reduction, tolerance = 1e-10)
  expect_equal(ed$mean_cv_reduction, mean(expected_reduction), tolerance = 1e-10)
  expect_equal(ed$median_cv_reduction, stats::median(expected_reduction), tolerance = 1e-10)
})

test_that("a well-behaved model shows a clear, non-negligible efficiency gain", {
  validated <- mk_good_model_fixture()
  result <- fit_of(validated)
  ed <- compute_efficiency_diagnostic(result)
  expect_gt(ed$median_cv_reduction, sae_diagnostics_config$efficiency_gain_threshold)
})

test_that("a model with no real relationship shows negligible or no efficiency gain", {
  validated <- mk_bad_model_fixture()
  result <- fit_of(validated)
  ed <- compute_efficiency_diagnostic(result)
  expect_lt(ed$median_cv_reduction, sae_diagnostics_config$efficiency_gain_threshold)
})

# ---- compute_report_verdict: the discriminating check ----------------------

test_that("verdict does not lead with failure for a well-behaved model", {
  validated <- mk_good_model_fixture()
  result <- fit_of(validated)
  diagnostics <- run_diagnostics(result, validated)
  expect_false(diagnostics$verdict$leads_with_failure)
  expect_length(diagnostics$verdict$reasons, 0)
})

test_that("verdict leads with failure for a model with no real relationship, citing both reasons", {
  validated <- mk_bad_model_fixture()
  result <- fit_of(validated)
  diagnostics <- run_diagnostics(result, validated)
  expect_true(diagnostics$verdict$leads_with_failure)
  expect_true(diagnostics$verdict$bias_fails)
  expect_true(diagnostics$verdict$efficiency_negligible)
  expect_setequal(diagnostics$verdict$reasons, c("verdict_bias_failed", "verdict_efficiency_negligible"))
})

test_that("verdict fires on bias alone when only the bias diagnostic fails", {
  bias_diag <- list(passes = FALSE)
  efficiency_diag <- list(median_cv_reduction = 0.5) # well above threshold
  v <- compute_report_verdict(bias_diag, efficiency_diag)
  expect_true(v$leads_with_failure)
  expect_true(v$bias_fails)
  expect_false(v$efficiency_negligible)
  expect_equal(v$reasons, "verdict_bias_failed")
})

test_that("verdict fires on efficiency alone when only the efficiency diagnostic fails", {
  bias_diag <- list(passes = TRUE)
  efficiency_diag <- list(median_cv_reduction = 0.001)
  v <- compute_report_verdict(bias_diag, efficiency_diag)
  expect_true(v$leads_with_failure)
  expect_false(v$bias_fails)
  expect_true(v$efficiency_negligible)
  expect_equal(v$reasons, "verdict_efficiency_negligible")
})

# ---- compute_model_diagnostics: residual/random-effect identity, influence -

test_that("standardised residuals and standardised random effects are the same quantity (documented identity)", {
  validated <- mk_good_model_fixture()
  result <- fit_of(validated)
  md <- compute_model_diagnostics(result)
  expect_equal(md$stud_resid, md$stud_random_effects, tolerance = 1e-8)
})

test_that("leverage values sum to the number of estimated parameters (hat-matrix sanity check)", {
  validated <- mk_good_model_fixture()
  result <- fit_of(validated)
  md <- compute_model_diagnostics(result)
  expect_equal(sum(md$leverage), nrow(result$coefficients), tolerance = 1e-6)
})

test_that("an injected extreme domain is ranked most influential by the Cook's-distance analog", {
  validated <- mk_good_model_fixture()
  validated$data$direct_est[1] <- validated$data$direct_est[1] * 5
  result <- fit_of(validated)
  md <- compute_model_diagnostics(result)
  expect_equal(unname(which.max(md$cooks_d)), 1L)
  expect_true(md$domain_id[1] %in% md$influential_domains)
})

test_that("Shapiro-Wilk statistics are NA rather than erroring below the minimum sample size", {
  set.seed(1)
  d <- data.frame(domain_id = c("A", "B"), direct_est = c(10, 20), direct_var = c(1, 1), x = c(1, 2))
  validated <- mk_validated(d, "x")
  result <- fit_fh_standard(validated)
  skip_if_not(isTRUE(result$converged), "degenerate 2-domain fit did not converge; nothing to test here")
  md <- compute_model_diagnostics(result)
  expect_true(is.na(md$shapiro_resid_p))
})

# ---- compute_shrinkage_data and classify_quality ---------------------------

test_that("compute_shrinkage_data carries n_domain through when the role is mapped", {
  validated <- mk_good_model_fixture()
  result <- fit_of(validated)
  sd_data <- compute_shrinkage_data(result, validated)
  expect_false(anyNA(sd_data$n_domain))
  expect_equal(sort(sd_data$domain_id), sort(validated$data$domain_id))
})

test_that("compute_shrinkage_data degrades to NA n_domain when the role is not mapped", {
  validated <- mk_good_model_fixture()
  validated$roles$n_domain <- NA_character_
  result <- fit_of(validated)
  sd_data <- compute_shrinkage_data(result, validated)
  expect_true(all(is.na(sd_data$n_domain)))
})

test_that("classify_quality applies the configured thresholds correctly", {
  result <- list(estimates = data.frame(
    domain_id = c("A", "B", "C", "D"), model_cv = c(0.10, 0.25, 0.40, NA),
    out_of_sample = c(FALSE, FALSE, FALSE, TRUE), stringsAsFactors = FALSE
  ))
  q <- classify_quality(result)
  expect_equal(q$quality_class, c("quality_publishable", "quality_caution", "quality_not_recommended", "quality_unknown"))
})

# ---- run_diagnostics: end-to-end shape check --------------------------------

test_that("run_diagnostics returns every documented top-level section", {
  validated <- mk_good_model_fixture()
  result <- fit_of(validated)
  diagnostics <- run_diagnostics(result, validated)
  expect_setequal(
    names(diagnostics),
    c("data_summary", "model_output", "model_diagnostics", "bias_diagnostic",
      "efficiency_diagnostic", "shrinkage_data", "quality", "verdict", "warnings")
  )
})

test_that("run_diagnostics works identically in ME mode (fh_r2/adj_r2 present, no crash)", {
  set.seed(3)
  m <- 40
  d <- data.frame(
    domain_id = sprintf("D%02d", 1:m), x = stats::rnorm(m, 50, 10), var_x = rep(2, m),
    stringsAsFactors = FALSE
  )
  u <- stats::rnorm(m, 0, 10)
  e <- stats::rnorm(m, 0, 5)
  d$direct_est <- 5 + 1.5 * d$x + u + e
  d$direct_var <- rep(25, m)

  validated <- list(
    data = d,
    roles = list(domain_id = "domain_id", direct_est = "direct_est", direct_var = "direct_var",
                 n_domain = NA_character_, auxiliaries = "x"),
    direct_var_input = "variance", direct_var_values = d$direct_var,
    aux_mode = "survey", aux_variance_map = list(x = "var_x"),
    out_of_sample = rep(FALSE, m), n_in_sample = m, n_out_of_sample = 0,
    errors = list(), warnings = list(), valid = TRUE
  )
  result <- fit_fh_me(validated)
  stopifnot(isTRUE(result$converged))

  diagnostics <- run_diagnostics(result, validated)
  expect_true(is.finite(diagnostics$model_output$fh_r2))
  expect_true(is.finite(diagnostics$model_output$adj_r2))
  expect_false(anyNA(diagnostics$model_diagnostics$stud_resid))
  expect_true(is.logical(diagnostics$verdict$leads_with_failure))
})

test_that("run_diagnostics does not warn and correctly aligns gamma with random_effects in ME mode with out-of-sample domains", {
  # Regression test: fit$model$gamma$Gamma is returned by emdi at full
  # length (in-sample + out-of-sample), while fit$model$random_effects is
  # in-sample only. Dividing the two directly recycles gamma silently
  # instead of erroring, producing wrong stud_random_effects. This fixture
  # -- unlike the ME fixture above, which has no out-of-sample domains and
  # therefore never exposed the bug -- plants out-of-sample rows so the
  # length mismatch actually occurs.
  set.seed(11)
  m_in <- 38
  m_out <- 12
  m <- m_in + m_out
  d <- data.frame(
    domain_id = sprintf("D%02d", 1:m), x = stats::rnorm(m, 50, 10), var_x = rep(2, m),
    stringsAsFactors = FALSE
  )
  u <- stats::rnorm(m, 0, 10)
  e <- stats::rnorm(m, 0, 5)
  d$direct_est <- 5 + 1.5 * d$x + u + e
  d$direct_var <- rep(25, m)
  out_idx <- (m_in + 1):m
  d$direct_est[out_idx] <- NA
  d$direct_var[out_idx] <- NA

  validated <- list(
    data = d,
    roles = list(domain_id = "domain_id", direct_est = "direct_est", direct_var = "direct_var",
                 n_domain = NA_character_, auxiliaries = "x"),
    direct_var_input = "variance", direct_var_values = d$direct_var,
    aux_mode = "survey", aux_variance_map = list(x = "var_x"),
    out_of_sample = is.na(d$direct_est), n_in_sample = m_in, n_out_of_sample = m_out,
    errors = list(), warnings = list(), valid = TRUE
  )
  result <- fit_fh_me(validated)
  stopifnot(isTRUE(result$converged))

  expect_no_warning(q <- extract_in_sample_fit_quantities(result))
  expect_length(q$gamma, m_in)
  expect_length(q$random_effects, m_in)
  expect_equal(length(q$stud_random_effects), length(q$stud_resid))
  # The raw (unstandardised) identity random_effects_i == gamma_i * raw_resid_i
  # holds exactly once gamma is correctly aligned to in-sample domains -- this
  # is the alignment check. (The further-standardised stud_resid/
  # stud_random_effects identity is documented as approximate rather than
  # exact in ME mode -- see extract_in_sample_fit_quantities()'s roxygen --
  # so it is not asserted here.)
  expect_equal(q$random_effects, q$gamma * q$raw_resid, tolerance = 1e-8)

  expect_no_warning(diagnostics <- run_diagnostics(result, validated))
  expect_false(anyNA(diagnostics$model_diagnostics$stud_random_effects))
})
