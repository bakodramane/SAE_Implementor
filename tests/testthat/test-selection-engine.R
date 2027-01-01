# Correctness tests for R/fct_selection.R (CLAUDE.md section A6).
#
# "The selection ran" means the search loop executed and returned a model
# without crashing. "The selection is honest" means the criterion was
# computed correctly and identically for every candidate, and -- critically
# in ME mode -- that each candidate was actually refit and scored as an ME
# model rather than ranked once under the standard model and switched. The
# test that most directly indicates dishonest ME selection is
# "select_auxiliaries_with_contrast picks the precise auxiliary under ME
# mode and the noisy one under standard mode" below: read its fixture's
# construction, not just its assertion -- it is engineered so the two modes
# are FORCED to disagree, not merely allowed to.

# ---- Planted-true-model fixture: x_true1 and x_true2 are the real signal,
# x_noise is pure noise. Every search strategy must recover exactly
# {x_true1, x_true2}. Parameters (seed, coefficients, variances) verified
# empirically during Phase 4 development to produce this recovery cleanly
# under every one of the four strategies; not tuned to any one algorithm.
mk_planted_model_fixture <- function() {
  set.seed(42)
  m <- 40
  domain_id <- sprintf("D%02d", 1:m)
  x_true1 <- stats::rnorm(m, 50, 10)
  x_true2 <- stats::rnorm(m, 20, 5)
  x_noise <- stats::rnorm(m, 0, 1)
  u <- stats::rnorm(m, 0, 3)
  e <- stats::rnorm(m, 0, 2)
  direct_est <- 10 + 0.5 * x_true1 + 1.2 * x_true2 + u + e
  direct_var <- rep(4, m)

  data <- data.frame(
    domain_id = domain_id, direct_est = direct_est, direct_var = direct_var,
    x_true1 = x_true1, x_true2 = x_true2, x_noise = x_noise,
    stringsAsFactors = FALSE
  )

  list(
    data = data,
    roles = list(
      domain_id = "domain_id", direct_est = "direct_est", direct_var = "direct_var",
      n_domain = NA_character_, auxiliaries = c("x_true1", "x_true2", "x_noise")
    ),
    direct_var_input = "variance", direct_var_values = direct_var,
    aux_mode = "census", aux_variance_map = NULL,
    out_of_sample = rep(FALSE, m), n_in_sample = m, n_out_of_sample = 0,
    errors = list(), warnings = list(), valid = TRUE
  )
}

# ---- ME-versus-standard divergence fixture: x_precise has a modest true
# coefficient and is measured very precisely (small paired sampling
# variance); x_noisy has a LARGER true coefficient -- so it wins on raw
# in-sample fit under standard-mode selection, which ignores measurement
# error entirely -- but is measured imprecisely (its paired sampling
# variance is 70% of its own between-domain variance, well within the
# Phase 2 plausibility threshold of 100%, so it is a legitimate candidate,
# not one intake would have already rejected). Selecting genuinely within
# the ME model via the Ybarra-Lohr correction must penalise x_noisy enough
# to flip the winner to x_precise. Verified empirically during Phase 4
# development (not assumed): standard-mode caic favours x_noisy
# (229 vs. 311), ME-mode caic favours x_precise (311 vs. 503) -- a genuine
# reversal, not a near-tie either mode could have produced by chance.
mk_me_divergence_fixture <- function() {
  set.seed(123)
  m <- 50
  domain_id <- sprintf("D%02d", 1:m)
  x_precise <- stats::rnorm(m, 50, 10)
  x_noisy <- stats::rnorm(m, 30, 8)
  u <- stats::rnorm(m, 0, 2)
  e <- stats::rnorm(m, 0, 2)
  direct_est <- 5 + 1.0 * x_precise + 3.0 * x_noisy + u + e
  direct_var <- rep(4, m)
  var_precise <- rep(2, m)
  var_noisy <- rep(45, m)

  data <- data.frame(
    domain_id = domain_id, direct_est = direct_est, direct_var = direct_var,
    x_precise = x_precise, x_noisy = x_noisy, var_precise = var_precise, var_noisy = var_noisy,
    stringsAsFactors = FALSE
  )

  list(
    data = data,
    roles = list(
      domain_id = "domain_id", direct_est = "direct_est", direct_var = "direct_var",
      n_domain = NA_character_, auxiliaries = c("x_precise", "x_noisy")
    ),
    direct_var_input = "variance", direct_var_values = direct_var,
    aux_mode = "survey",
    aux_variance_map = list(x_precise = "var_precise", x_noisy = "var_noisy"),
    out_of_sample = rep(FALSE, m), n_in_sample = m, n_out_of_sample = 0,
    errors = list(), warnings = list(), valid = TRUE
  )
}

# ---- Planted-true-model recovery, every search strategy --------------------

test_that("forward search recovers the planted true model", {
  validated <- mk_planted_model_fixture()
  res <- select_auxiliaries(validated, "fh_standard", criterion = "caic", search = "forward")
  expect_true(res$converged)
  expect_setequal(res$auxiliaries, c("x_true1", "x_true2"))
})

test_that("backward search recovers the planted true model", {
  validated <- mk_planted_model_fixture()
  res <- select_auxiliaries(validated, "fh_standard", criterion = "caic", search = "backward")
  expect_true(res$converged)
  expect_setequal(res$auxiliaries, c("x_true1", "x_true2"))
})

test_that("both-direction search recovers the planted true model", {
  validated <- mk_planted_model_fixture()
  res <- select_auxiliaries(validated, "fh_standard", criterion = "caic", search = "both")
  expect_true(res$converged)
  expect_setequal(res$auxiliaries, c("x_true1", "x_true2"))
})

test_that("exhaustive search recovers the planted true model", {
  validated <- mk_planted_model_fixture()
  res <- select_auxiliaries(validated, "fh_standard", criterion = "caic", search = "exhaustive")
  expect_true(res$converged)
  expect_setequal(res$auxiliaries, c("x_true1", "x_true2"))
})

# ---- Independent criterion recomputation: the honesty check ---------------

test_that("every recorded criterion value in the selection path matches an independent recomputation", {
  validated <- mk_planted_model_fixture()
  res <- select_auxiliaries(validated, "fh_standard", criterion = "caic", search = "exhaustive")
  expect_true(res$converged)

  mismatches <- 0
  for (i in seq_len(nrow(res$path))) {
    row <- res$path[i, ]
    if (is.na(row$criterion)) next
    aux_set <- if (nzchar(row$auxiliaries)) strsplit(row$auxiliaries, ", ")[[1]] else character(0)
    refit <- fit_candidate(validated, "fh_standard", aux_set)
    recomputed <- compute_criterion(refit, "caic")
    if (abs(recomputed - row$criterion) > 1e-6) mismatches <- mismatches + 1
  }
  expect_equal(mismatches, 0)
})

# ---- Force-include / force-exclude, every search strategy ------------------

test_that("forward search respects force-include and force-exclude", {
  validated <- mk_planted_model_fixture()
  res <- select_auxiliaries(
    validated, "fh_standard", criterion = "caic", search = "forward",
    force_include = "x_noise", force_exclude = "x_true2"
  )
  expect_true(res$converged)
  expect_true("x_noise" %in% res$auxiliaries)
  expect_false("x_true2" %in% res$auxiliaries)
})

test_that("backward search respects force-include and force-exclude", {
  validated <- mk_planted_model_fixture()
  res <- select_auxiliaries(
    validated, "fh_standard", criterion = "caic", search = "backward",
    force_include = "x_noise", force_exclude = "x_true2"
  )
  expect_true(res$converged)
  expect_true("x_noise" %in% res$auxiliaries)
  expect_false("x_true2" %in% res$auxiliaries)
})

test_that("both-direction search respects force-include and force-exclude", {
  validated <- mk_planted_model_fixture()
  res <- select_auxiliaries(
    validated, "fh_standard", criterion = "caic", search = "both",
    force_include = "x_noise", force_exclude = "x_true2"
  )
  expect_true(res$converged)
  expect_true("x_noise" %in% res$auxiliaries)
  expect_false("x_true2" %in% res$auxiliaries)
})

test_that("exhaustive search respects force-include and force-exclude", {
  validated <- mk_planted_model_fixture()
  res <- select_auxiliaries(
    validated, "fh_standard", criterion = "caic", search = "exhaustive",
    force_include = "x_noise", force_exclude = "x_true2"
  )
  expect_true(res$converged)
  expect_true("x_noise" %in% res$auxiliaries)
  expect_false("x_true2" %in% res$auxiliaries)
})

test_that("force-including and force-excluding the same auxiliary is refused with a translated error", {
  validated <- mk_planted_model_fixture()
  res <- select_auxiliaries(
    validated, "fh_standard", force_include = "x_true1", force_exclude = "x_true1"
  )
  expect_false(res$converged)
  expect_equal(res$error$rule, "selection_force_conflict")
})

# ---- THE KEY TEST: ME-mode selection genuinely diverges from standard-mode

test_that("select_auxiliaries_with_contrast: ME mode picks the precise auxiliary, standard mode picks the noisy one", {
  validated <- mk_me_divergence_fixture()
  outcome <- select_auxiliaries_with_contrast(validated, criterion = "caic", search = "forward")

  expect_true(outcome$primary$converged)
  expect_true(outcome$contrast$converged)
  expect_equal(outcome$primary$method, "fh_me")
  expect_equal(outcome$contrast$method, "fh_standard")

  # This is the assertion the whole phase turns on: the ME-mode search,
  # genuinely refitting each candidate via fit_fh_me(), must reject the
  # noisy auxiliary that the standard-mode search (which never sees the
  # measurement-error variance at all) accepts.
  expect_true("x_precise" %in% outcome$primary$auxiliaries)
  expect_false("x_noisy" %in% outcome$primary$auxiliaries)
  expect_true("x_noisy" %in% outcome$contrast$auxiliaries)

  expect_true(outcome$diverges)
  expect_true("x_noisy" %in% outcome$only_in_other)
})

test_that("in census mode, select_auxiliaries_with_contrast never runs (or needs) a shadow selection", {
  validated <- mk_planted_model_fixture()
  outcome <- select_auxiliaries_with_contrast(validated, criterion = "caic", search = "forward")
  expect_null(outcome$contrast)
  expect_false(outcome$diverges)
  expect_equal(outcome$primary$method, "fh_standard")
})

test_that("every ME-mode candidate is genuinely refit as an ME model, never scored via a standard-mode shortcut", {
  # Directly probes fit_candidate() rather than the search wrapper: the
  # method returned on the fitted result must be "fh_me" for every
  # candidate subset an ME-mode search could visit, including the
  # single-auxiliary and full-set candidates.
  validated <- mk_me_divergence_fixture()
  for (subset in list("x_precise", "x_noisy", c("x_precise", "x_noisy"))) {
    r <- fit_candidate(validated, "fh_me", subset)
    expect_true(r$converged, info = paste(subset, collapse = ","))
    expect_equal(r$method, "fh_me", info = paste(subset, collapse = ","))
    expect_equal(r$emdi_fit$method$method, "me", info = paste(subset, collapse = ","))
  }
})

# ---- Signal-to-noise display (CLAUDE.md section A6) ------------------------

test_that("compute_signal_to_noise reports the expected ratio direction for the divergence fixture", {
  validated <- mk_me_divergence_fixture()
  snr <- compute_signal_to_noise(validated)
  expect_setequal(snr$auxiliary, c("x_precise", "x_noisy"))

  precise_ratio <- snr$ratio[snr$auxiliary == "x_precise"]
  noisy_ratio <- snr$ratio[snr$auxiliary == "x_noisy"]
  expect_true(noisy_ratio > precise_ratio)
  expect_true(precise_ratio < 0.1) # very precise by construction
  expect_true(noisy_ratio > 0.5) # noisy but still under the Phase 2 validity threshold of 1.0
})

test_that("compute_signal_to_noise is not offered/computed in census mode", {
  validated <- mk_planted_model_fixture()
  res <- select_auxiliaries(validated, "fh_standard", search = "forward")
  expect_null(res$signal_to_noise)
})

# ---- Ceilings and tractability ---------------------------------------------

test_that("exhaustive search is refused with a translated error above the tractability ceiling", {
  validated <- mk_planted_model_fixture()
  validated$roles$auxiliaries <- paste0("v", 1:12)
  for (v in paste0("v", 1:12)) validated$data[[v]] <- stats::rnorm(validated$n_in_sample)

  res <- select_auxiliaries(validated, "fh_standard", search = "exhaustive")
  expect_false(res$converged)
  expect_equal(res$error$rule, "selection_exhaustive_too_large")
})

test_that("a candidate count above the auxiliary ceiling produces a warning, not a block", {
  validated <- mk_planted_model_fixture()
  # n_in_sample = 40 -> ceiling well below 8 free auxiliaries with the
  # default min_obs_per_parameter, so this should warn but still run.
  validated$roles$auxiliaries <- paste0("v", 1:8)
  for (v in paste0("v", 1:8)) validated$data[[v]] <- stats::rnorm(validated$n_in_sample)

  res <- select_auxiliaries(validated, "fh_standard", search = "forward")
  expect_true(res$converged)
  expect_true(any(vapply(res$warnings, function(w) w$rule == "selection_ceiling_warning", logical(1))))
})

# ---- Degenerate cases -------------------------------------------------------

test_that("degenerate case: a single candidate auxiliary is handled by every search strategy", {
  validated <- mk_planted_model_fixture()
  validated$roles$auxiliaries <- "x_true1"
  for (search in sae_selection_config$searches) {
    res <- select_auxiliaries(validated, "fh_standard", search = search)
    expect_true(res$converged, info = search)
    expect_true(all(res$auxiliaries %in% "x_true1"), info = search)
  }
})

test_that("degenerate case: every auxiliary force-included leaves nothing to search, but still returns a model", {
  validated <- mk_planted_model_fixture()
  res <- select_auxiliaries(
    validated, "fh_standard", search = "forward",
    force_include = validated$roles$auxiliaries
  )
  expect_true(res$converged)
  expect_setequal(res$auxiliaries, validated$roles$auxiliaries)
  expect_equal(nrow(res$path), 1) # nothing left to try beyond the forced starting model
})

test_that("degenerate case: ME-mode search never fits an empty (zero-auxiliary) candidate", {
  validated <- mk_me_divergence_fixture()
  res <- select_auxiliaries(validated, "fh_me", search = "backward")
  expect_true(res$converged)
  # Backward elimination must stop before removing the last auxiliary,
  # since fit_fh_me() cannot fit an empty right-hand side.
  expect_true(length(res$auxiliaries) >= 1)
  empty_rows <- res$path[res$path$auxiliaries == "" & !is.na(res$path$criterion), ]
  expect_equal(nrow(empty_rows), 0)
})

# ---- Selection-path structure (CLAUDE.md section A6: "not a black box") ----

test_that("the selection path is a structured, inspectable object with the documented columns", {
  validated <- mk_planted_model_fixture()
  res <- select_auxiliaries(validated, "fh_standard", search = "forward")
  expect_s3_class(res$path, "data.frame")
  expect_setequal(names(res$path), c("step", "action", "variable", "auxiliaries", "criterion", "chosen", "final"))
  expect_equal(sum(res$path$final), 1)
})

test_that("criterion_is_better orders AIC-family criteria ascending and adjr2 descending", {
  expect_true(criterion_is_better(10, 20, "caic"))
  expect_false(criterion_is_better(20, 10, "caic"))
  expect_true(criterion_is_better(0.8, 0.6, "adjr2"))
  expect_false(criterion_is_better(0.6, 0.8, "adjr2"))
  expect_false(criterion_is_better(NA_real_, 10, "caic"))
})

# ---- ME mode WITH out-of-sample domains (CLAUDE.md section A11 amendment) --
#
# Every ME fixture above -- mk_me_divergence_fixture() included -- has
# `out_of_sample = rep(FALSE, m)`. That is precisely the pattern that hid
# the Phase 5 gamma-subset diagnostics bug: an ME fit's internal tables can
# differ in length between "every domain" and "in-sample domains only", and
# a same-length fixture can never expose a bug in code that is supposed to
# subset one to the other, because there is nothing to subset away. This
# fixture genuinely has 12 out-of-sample domains (missing direct_est) so
# that in-sample-only computations actually have fewer rows than the full
# domain set, empirically verified (not assumed) below.
mk_me_oos_fixture <- function() {
  set.seed(11)
  m_in <- 38
  m_out <- 12
  m <- m_in + m_out
  domain_id <- sprintf("D%02d", 1:m)
  x_true1 <- stats::rnorm(m, 50, 10)
  x_true2 <- stats::rnorm(m, 20, 5) # candidate auxiliary with no real effect below
  u <- stats::rnorm(m, 0, 10)
  e <- stats::rnorm(m, 0, 5)
  direct_est <- 5 + 1.5 * x_true1 + u + e
  direct_var <- rep(25, m)
  out_idx <- (m_in + 1):m
  direct_est[out_idx] <- NA
  direct_var[out_idx] <- NA

  data <- data.frame(
    domain_id = domain_id, direct_est = direct_est, direct_var = direct_var,
    x_true1 = x_true1, x_true2 = x_true2, var_true1 = rep(2, m), var_true2 = rep(1.5, m),
    stringsAsFactors = FALSE
  )

  list(
    data = data,
    roles = list(
      domain_id = "domain_id", direct_est = "direct_est", direct_var = "direct_var",
      n_domain = NA_character_, auxiliaries = c("x_true1", "x_true2")
    ),
    direct_var_input = "variance", direct_var_values = direct_var,
    aux_mode = "survey",
    aux_variance_map = list(x_true1 = "var_true1", x_true2 = "var_true2"),
    out_of_sample = is.na(direct_est), n_in_sample = m_in, n_out_of_sample = m_out,
    errors = list(), warnings = list(), valid = TRUE
  )
}

test_that("select_auxiliaries completes and returns a valid model in ME mode with out-of-sample domains present", {
  validated <- mk_me_oos_fixture()
  stopifnot(validated$n_out_of_sample == 12) # confirm the fixture genuinely has OOS domains

  res <- select_auxiliaries(validated, "fh_me", criterion = "caic", search = "forward")
  expect_true(res$converged)
  expect_true(length(res$auxiliaries) >= 1)
  expect_true(isTRUE(res$result$converged))

  # The final model must genuinely have predicted the out-of-sample domains
  # synthetically, not merely "not crashed" -- a direct estimate for none of
  # them, a model estimate for all of them.
  oos_est <- res$result$estimates[res$result$estimates$out_of_sample, ]
  expect_equal(nrow(oos_est), 12)
  expect_true(all(is.na(oos_est$direct_est)))
  expect_false(anyNA(oos_est$model_est))
})

test_that("residual_based_criterion is computed from in-sample domains only, not the full domain set, in ME mode with out-of-sample domains present", {
  # THE substantive check for this layer: the selection-layer analogue of
  # the exact gamma bug. If the criterion were ever computed over a vector
  # that silently included (or recycled against) the 12 out-of-sample rows,
  # this independent recomputation -- built from first principles, not by
  # calling residual_based_criterion() itself -- would disagree with it.
  validated <- mk_me_oos_fixture()
  candidate <- fit_candidate(validated, "fh_me", c("x_true1", "x_true2"))
  stopifnot(isTRUE(candidate$converged))

  fit <- candidate$emdi_fit
  response_var <- as.character(fit$fixed[[2]])
  combined <- fit$framework$combined_data
  in_sample_rows <- !is.na(combined[[response_var]])

  # The full combined_data table genuinely contains all 50 domains, and
  # only 38 of them are in-sample -- proving this fixture actually
  # exercises a length mismatch, not merely resembling one.
  expect_equal(nrow(combined), 50)
  expect_equal(sum(in_sample_rows), 38)
  expect_length(fit$model$fitted, 38)

  direct_in_sample <- as.numeric(combined[[response_var]][in_sample_rows])
  fitted_vals <- as.numeric(fit$model$fitted)
  n <- length(direct_in_sample)
  rss <- sum((direct_in_sample - fitted_vals)^2)
  k <- nrow(candidate$coefficients) + 1L
  expected_aic <- n * log(rss / n) + 2 * k

  expect_no_warning(actual_aic <- residual_based_criterion(candidate, "aic"))
  expect_equal(actual_aic, expected_aic, tolerance = 1e-8)
  expect_equal(n, validated$n_in_sample)
})

# ---- Phase S3: selection under the spatial model (CLAUDE.md section A5.5) --
#
# "Selection runs within the spatial model" means literally this: every
# candidate in every search strategy is a genuine fit_fh_spatial() call
# against the real, domain_id-keyed W -- not a standard-model shortcut. The
# fixture below plants a genuine SAR-correlated random effect on real
# commune coordinates (the same construction the spike and Phase S2's own
# tests use), verified empirically (not assumed) to recover the planted
# true model under every search strategy before being committed here (see
# the scratch verification this phase's development ran, mirroring
# mk_planted_model_fixture()'s own discipline).
mk_planted_spatial_fixture <- function() {
  co <- utils::read.csv(testthat::test_path("fixtures", "spatial_communes_359.csv"), stringsAsFactors = FALSE)[1:45, ]
  built <- build_spatial_weights(co$domain_id, co$longitude, co$latitude, method = "knn", k = 5)
  m <- length(built$domain_ids)

  set.seed(2024)
  x_true1 <- stats::rnorm(m, 50, 10)
  x_true2 <- stats::rnorm(m, 20, 5)
  x_noise <- stats::rnorm(m, 0, 1)
  iar <- diag(m) - 0.5 * built$W
  u <- as.numeric(solve(iar) %*% stats::rnorm(m, 0, sqrt(2)))
  direct_est <- 10 + 0.8 * x_true1 + 1.5 * x_true2 + u + stats::rnorm(m, 0, 1)
  direct_var <- rep(1, m)

  data <- data.frame(
    domain_id = built$domain_ids, direct_est = direct_est, direct_var = direct_var,
    x_true1 = x_true1, x_true2 = x_true2, x_noise = x_noise,
    stringsAsFactors = FALSE
  )
  validated <- list(
    data = data,
    roles = list(domain_id = "domain_id", direct_est = "direct_est", direct_var = "direct_var",
                 n_domain = NA_character_, auxiliaries = c("x_true1", "x_true2", "x_noise")),
    direct_var_input = "variance", direct_var_values = direct_var,
    aux_mode = "census", aux_variance_map = NULL,
    out_of_sample = rep(FALSE, m), n_in_sample = m, n_out_of_sample = 0,
    errors = list(), warnings = list(), valid = TRUE
  )
  spatial <- list(valid = TRUE, W = built$W, w_domain_ids = built$domain_ids)
  list(validated = validated, spatial = spatial)
}

test_that("forward/backward/both/exhaustive search all recover the planted true model under the spatial fit", {
  fx <- mk_planted_spatial_fixture()
  for (search in sae_selection_config$searches) {
    res <- select_auxiliaries(fx$validated, "fh_spatial", criterion = "caic", search = search, spatial = fx$spatial)
    expect_true(res$converged, info = search)
    expect_setequal(res$auxiliaries, c("x_true1", "x_true2"))
    expect_equal(res$result$method, "fh_spatial", info = search)
  }
})

test_that("every recorded criterion value in the spatial selection path matches an independent recomputation", {
  fx <- mk_planted_spatial_fixture()
  res <- select_auxiliaries(fx$validated, "fh_spatial", criterion = "caic", search = "exhaustive", spatial = fx$spatial)
  expect_true(res$converged)

  mismatches <- 0
  for (i in seq_len(nrow(res$path))) {
    row <- res$path[i, ]
    if (is.na(row$criterion)) next
    aux_set <- if (nzchar(row$auxiliaries)) strsplit(row$auxiliaries, ", ")[[1]] else character(0)
    refit <- fit_candidate(fx$validated, "fh_spatial", aux_set, fx$spatial)
    recomputed <- compute_criterion(refit, "caic")
    if (abs(recomputed - row$criterion) > 1e-6) mismatches <- mismatches + 1
  }
  expect_equal(mismatches, 0)
})

test_that("compute_criterion() for a spatial fit uses emdi's own AIC/BIC/AdjR2, but falls back to the residual family for KIC (spatial model_select has no KIC)", {
  fx <- mk_planted_spatial_fixture()
  r <- fit_candidate(fx$validated, "fh_spatial", c("x_true1", "x_true2"), fx$spatial)
  expect_true(r$converged)

  ms <- r$emdi_fit$model$model_select
  expect_setequal(names(ms), c("loglike", "AIC", "BIC", "AdjR2", "FH_R2"))
  expect_false("KIC" %in% names(ms))

  expect_equal(compute_criterion(r, "aic"), ms$AIC[1])
  expect_equal(compute_criterion(r, "bic"), ms$BIC[1])
  expect_equal(compute_criterion(r, "adjr2"), ms$AdjR2[1])
  # KIC: no native column exists, so this MUST equal the residual-based
  # fallback exactly, not emdi's (nonexistent) own value.
  expect_equal(compute_criterion(r, "kic"), residual_based_criterion(r, "kic"))
})

test_that("force-include and force-exclude are respected under the spatial model", {
  fx <- mk_planted_spatial_fixture()
  res <- select_auxiliaries(
    fx$validated, "fh_spatial", criterion = "caic", search = "forward",
    force_include = "x_noise", force_exclude = "x_true2", spatial = fx$spatial
  )
  expect_true(res$converged)
  expect_true("x_noise" %in% res$auxiliaries)
  expect_false("x_true2" %in% res$auxiliaries)
})

test_that("spatial selection with out-of-sample domains present completes, and the final model's estimates carry has_mse correctly (Invariant 1 threaded through selection)", {
  fx <- mk_planted_spatial_fixture()
  set.seed(55)
  m <- nrow(fx$validated$data)
  oos_idx <- sort(sample(seq_len(m), 8))
  data_oos <- fx$validated$data
  data_oos$direct_est[oos_idx] <- NA
  data_oos$direct_var[oos_idx] <- NA
  validated_oos <- fx$validated
  validated_oos$data <- data_oos
  validated_oos$out_of_sample <- is.na(data_oos$direct_est)
  validated_oos$n_in_sample <- sum(!is.na(data_oos$direct_est))
  validated_oos$n_out_of_sample <- sum(is.na(data_oos$direct_est))
  stopifnot(validated_oos$n_out_of_sample == 8) # sanity: genuinely has OOS domains

  res <- select_auxiliaries(validated_oos, "fh_spatial", criterion = "caic", search = "forward", spatial = fx$spatial)
  expect_true(res$converged)
  expect_true(isTRUE(res$result$converged))

  est <- res$result$estimates
  oos_rows <- est[est$out_of_sample, ]
  in_rows <- est[!est$out_of_sample, ]
  expect_equal(nrow(oos_rows), 8L)
  expect_true(all(!oos_rows$has_mse))
  expect_true(all(is.na(oos_rows$model_mse)))
  expect_true(all(!is.na(oos_rows$model_est))) # still a synthetic point estimate
  expect_true(all(in_rows$has_mse))
  expect_true(all(!is.na(in_rows$model_mse)))
})

test_that("select_auxiliaries() with method_key = \"fh_spatial\" refuses gracefully (does not crash) when spatial input is missing, exactly like fit_fh_spatial() itself", {
  fx <- mk_planted_spatial_fixture()
  res <- select_auxiliaries(fx$validated, "fh_spatial", criterion = "caic", search = "backward", spatial = NULL)
  expect_true(res$converged) # the SEARCH still "converges" (returns a result)...
  expect_false(isTRUE(res$result$converged)) # ...but every candidate fit fails, so its own result did not
  expect_equal(res$result$error$rule, "fh_spatial_missing_input")
})

test_that("force-include and force-exclude are respected under ME mode with out-of-sample domains present", {
  validated <- mk_me_oos_fixture()

  res_include <- select_auxiliaries(validated, "fh_me", criterion = "caic", search = "forward", force_include = "x_true2")
  expect_true(res_include$converged)
  expect_true("x_true2" %in% res_include$auxiliaries)

  res_exclude <- select_auxiliaries(validated, "fh_me", criterion = "caic", search = "forward", force_exclude = "x_true2")
  expect_true(res_exclude$converged)
  expect_false("x_true2" %in% res_exclude$auxiliaries)
})
