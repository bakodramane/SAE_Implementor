# Correctness tests for fit_fh_standard() (CLAUDE.md section A5.1). The
# published-example test is the phase's correctness anchor: "it ran" and
# "it is correct" are different claims, and this is the test that actually
# checks the second one, not just the first.

# Deliberately not library(emdi): app.R never attaches emdi (R/fct_fh.R and
# R/fct_fh_me.R call it fully qualified, emdi::fh()), so this suite must not
# either -- attaching it here would mask a missing emdi:: prefix elsewhere
# in the estimation code exactly the way it did during Phase 3 development
# (see docs/DEVELOPMENT.md).
data("eusilcA_smpAgg", package = "emdi", envir = environment())

# Tolerance rationale: emdi::fh() is a deterministic call into the same
# published algorithm on the same data, so an exact match is expected in
# principle. 1e-4 (relative) is used rather than a stricter bound for two
# concrete reasons: (1) the reference figures below are themselves recorded
# to about 6-7 significant figures (from the Phase 0 spike, verified
# bit-identical native-vs-Wasm at the time), so demanding more precision
# than the reference carries would be meaningless; (2) REML is an
# iterative numerical optimisation, and a looser cross-platform/BLAS
# tolerance is legitimate. Critically, 1e-4 is still far tighter than "an
# obviously wrong Ci array": building fct_fh_me.R's Ci array with a
# plausible-looking but wrong placeholder for out-of-sample domains
# (explored empirically during Phase 3 -- see docs/DEVELOPMENT.md and
# R/fct_fh_me.R's own documentation) shifted coefficients by roughly
# 0.1-0.5%, an order of magnitude larger than this tolerance. A tolerance
# loose enough to pass that kind of error would not be doing its job; this
# one would catch it.
published_tolerance <- 1e-4

mk_validated <- function(d, auxiliaries, n_domain = NA_character_) {
  list(
    data = d,
    roles = list(domain_id = "Domain", direct_est = "Mean", direct_var = "Var_Mean",
                 n_domain = n_domain, auxiliaries = auxiliaries),
    direct_var_input = "variance", direct_var_values = d$Var_Mean,
    aux_mode = "census", aux_variance_map = NULL,
    out_of_sample = is.na(d$Mean), n_in_sample = sum(!is.na(d$Mean)), n_out_of_sample = sum(is.na(d$Mean)),
    errors = list(), warnings = list(), valid = TRUE
  )
}

coef_of <- function(result, term) result$coefficients$estimate[result$coefficients$term == term]

# ---- Published-example reproduction: the correctness anchor ---------------

test_that("fit_fh_standard reproduces emdi's own eusilcA_smpAgg example to the stated tolerance", {
  validated <- mk_validated(eusilcA_smpAgg, c("Cash", "MTMED"))
  r <- fit_fh_standard(validated)

  expect_true(r$converged)
  expect_false(r$collapsed)

  # Reference values verified in the Phase 0 feasibility spike (bit-identical
  # native R vs. WebAssembly at the time) -- see docs/phase-0/RECOMMENDATION.md.
  expect_equal(coef_of(r, "(Intercept)"), 6916.462, tolerance = published_tolerance)
  expect_equal(coef_of(r, "Cash"), 0.3441465, tolerance = published_tolerance)
  expect_equal(coef_of(r, "MTMED"), 16254.41, tolerance = published_tolerance)
  expect_equal(r$sigmau2, 1461235, tolerance = published_tolerance)

  # At least one MSE/CV value against its known figure (first domain,
  # Amstetten): also verified directly against emdi's own estimators()
  # output during Phase 3 development.
  expect_equal(r$estimates$model_est[1], 14481.52, tolerance = published_tolerance)
  expect_equal(r$estimates$model_mse[1], 598080.3, tolerance = published_tolerance)
})

test_that("fit_fh_standard's uniform result has the documented shape on success", {
  r <- fit_fh_standard(mk_validated(eusilcA_smpAgg, c("Cash", "MTMED")))
  expect_true(r$converged)
  expect_null(r$error)
  expect_setequal(
    names(r),
    c("method", "converged", "collapsed", "sigmau2", "coefficients", "estimates",
      "variance_method", "mse_type", "n_in_sample", "n_out_of_sample", "warnings", "error", "emdi_fit")
  )
  expect_setequal(
    names(r$estimates),
    c("domain_id", "direct_est", "direct_mse", "direct_cv", "model_est", "model_mse", "model_cv", "out_of_sample")
  )
})

test_that("fit_fh_standard accepts every advertised variance_method without erroring", {
  for (vm in sae_estimation_config$standard_variance_methods) {
    r <- fit_fh_standard(mk_validated(eusilcA_smpAgg, c("Cash", "MTMED")), variance_method = vm)
    expect_true(r$converged, info = vm)
    expect_equal(r$variance_method, vm, info = vm)
  }
})

test_that("fit_fh_standard rejects an unsupported variance_method with a translated error, not a raw one", {
  r <- fit_fh_standard(mk_validated(eusilcA_smpAgg, c("Cash", "MTMED")), variance_method = "reblup")
  expect_false(r$converged)
  expect_equal(r$error$rule, "fh_bad_variance_method")
})

# ---- Degenerate cases (CLAUDE.md section A11) -------------------------------

test_that("degenerate case: zero/near-zero random-effect variance is detected and warned, not silently absorbed", {
  set.seed(1)
  n <- 30
  synth <- data.frame(Domain = paste0("D", 1:n), Cash = seq(1000, 5000, length.out = n))
  synth$Mean <- 100 + 2 * synth$Cash + rnorm(n, 0, 0.001)
  synth$Var_Mean <- rep(1, n)

  r <- fit_fh_standard(mk_validated(synth, "Cash"))
  expect_true(r$converged)
  expect_true(r$collapsed)
  expect_true(any(vapply(r$warnings, function(w) w$rule == "sigmau2_collapsed", logical(1))))
})

test_that("degenerate case: a single auxiliary fits normally", {
  r <- fit_fh_standard(mk_validated(eusilcA_smpAgg, "Cash"))
  expect_true(r$converged)
  expect_equal(nrow(r$coefficients), 2) # intercept + one auxiliary
})

test_that("degenerate case: all domains out-of-sample fails gracefully, not with a raw error", {
  set.seed(1)
  d <- data.frame(Domain = paste0("D", 1:20), Mean = NA_real_, Var_Mean = NA_real_,
                  Cash = rnorm(20, 5000, 500))
  r <- fit_fh_standard(mk_validated(d, "Cash"))
  expect_false(r$converged)
  expect_equal(r$error$rule, "fh_non_convergence")
  expect_null(r$estimates)
})

test_that("degenerate case: a single in-sample domain fails gracefully, not with a raw error", {
  d <- data.frame(
    Domain = paste0("D", 1:20),
    Mean = c(15000, rep(NA, 19)), Var_Mean = c(900000, rep(NA, 19)),
    Cash = rnorm(20, 5000, 500)
  )
  r <- fit_fh_standard(mk_validated(d, "Cash"))
  expect_false(r$converged)
  expect_equal(r$error$rule, "fh_non_convergence")
})

test_that("degenerate case: perfectly collinear auxiliaries produce a translated non-convergence error", {
  tiny <- data.frame(Domain = c("A", "B", "C"), Mean = c(10, 20, 15), Var_Mean = c(1, 1, 1),
                     X1 = c(1, 2, 3), X2 = c(2, 4, 6))
  r <- fit_fh_standard(mk_validated(tiny, c("X1", "X2")))
  expect_false(r$converged)
  expect_equal(r$error$rule, "fh_non_convergence")
  expect_true(nzchar(r$error$key))
})

test_that("degenerate case: extreme sampling variances still fit, with no NA/Inf propagating silently", {
  d <- eusilcA_smpAgg
  set.seed(2)
  extreme_idx <- sample(seq_len(nrow(d)), 5)
  d$Var_Mean[extreme_idx[1:2]] <- 1e-6
  d$Var_Mean[extreme_idx[3:5]] <- 1e15

  r <- fit_fh_standard(mk_validated(d, c("Cash", "MTMED")))
  expect_true(r$converged)
  expect_false(any(!is.finite(r$estimates$model_est)))
  expect_false(any(!is.finite(r$estimates$model_mse)))
  expect_false(any(!is.finite(r$coefficients$estimate)))
})

# ---- Non-convergence produces a translated message, never a raw R error ----

test_that("non-convergence never leaks a raw R condition object or class to the caller", {
  tiny <- data.frame(Domain = c("A", "B", "C"), Mean = c(10, 20, 15), Var_Mean = c(1, 1, 1),
                     X1 = c(1, 2, 3), X2 = c(2, 4, 6))
  r <- fit_fh_standard(mk_validated(tiny, c("X1", "X2")))
  expect_false(inherits(r, "error") || inherits(r, "condition"))
  expect_type(r$error$key, "character")
  expect_type(r$error$params, "list")
})
