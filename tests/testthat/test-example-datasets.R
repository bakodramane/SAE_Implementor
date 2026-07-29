# THE KEY CHECK for Phase 7 (CLAUDE.md Part B, Phase 7).
#
# The deliverable in this phase is teaching material, not code -- so the
# failure mode this file exists to catch is a dataset (or its codebook)
# CLAIMING to demonstrate an outcome the app does not actually produce.
# Every assertion below runs the real pipeline functions
# (validate_data(), fit_fh_standard(), fit_fh_me(), run_diagnostics()) on
# the actual bundled CSV, not a hand-built fixture standing in for it, and
# checks the exact outcome documented in that dataset's codebook
# (inst/extdata/*_codebook.md) and in inst/extdata/README.md. If any of
# these assertions ever fails, the corresponding codebook/README/user-guide
# claim is now false and must be fixed before anything else in this phase.

extdata_path <- function(name) testthat::test_path("..", "..", "inst", "extdata", name)

read_example <- function(name) utils::read.csv(extdata_path(name), stringsAsFactors = FALSE)

test_that("example_census_cereal_yield.csv: validates cleanly, converges, and PASSES both diagnostics (the clean baseline)", {
  d <- read_example("example_census_cereal_yield.csv")
  roles <- list(
    domain_id = "domain_id", direct_est = "direct_est", direct_var = "direct_var",
    n_domain = "n_domain", auxiliaries = "cultivated_area_1000ha"
  )
  v <- validate_data(d, roles, direct_var_input = "variance", aux_mode = "census")

  expect_true(v$valid)
  expect_length(v$errors, 0)
  expect_equal(v$n_in_sample, 45)
  expect_equal(v$n_out_of_sample, 0) # this dataset's whole point is "no out-of-sample domains"

  r <- fit_fh_standard(v)
  expect_true(r$converged)
  expect_false(r$collapsed)

  diagnostics <- run_diagnostics(r, v)
  expect_true(diagnostics$bias_diagnostic$passes)
  expect_gt(diagnostics$efficiency_diagnostic$median_cv_reduction, sae_diagnostics_config$efficiency_gain_threshold)
  expect_false(diagnostics$verdict$leads_with_failure)
  expect_length(diagnostics$verdict$reasons, 0)
})

test_that("example_survey_livestock_me.csv: validates cleanly, fits the ME model, has genuine out-of-sample domains with synthetic predictions, and PASSES both diagnostics", {
  d <- read_example("example_survey_livestock_me.csv")
  roles <- list(
    domain_id = "domain_id", direct_est = "direct_est", direct_var = "direct_var",
    n_domain = "n_domain", auxiliaries = "fodder_area_ha"
  )
  v <- validate_data(
    d, roles, direct_var_input = "variance", aux_mode = "survey",
    aux_variance_map = list(fodder_area_ha = "fodder_area_ha_var")
  )

  expect_true(v$valid)
  expect_length(v$errors, 0)
  expect_equal(v$n_in_sample, 38)
  expect_equal(v$n_out_of_sample, 12) # the whole point of this dataset

  r <- fit_fh_me(v)
  expect_true(r$converged)

  # The out-of-sample domains must genuinely have no direct estimate, and
  # the app must genuinely have predicted them synthetically -- not "the
  # column exists" but "every one of those 12 rows has a real model_est
  # and no direct_est".
  oos <- r$estimates[r$estimates$out_of_sample, ]
  expect_equal(nrow(oos), 12)
  expect_true(all(is.na(oos$direct_est)))
  expect_false(anyNA(oos$model_est))
  # Verified empirically (not assumed): unlike the standard-FH jackknife/
  # analytical MSE, emdi::fh(method = "me")'s jackknife MSE is NA for
  # out-of-sample domains -- there is no leave-one-domain-out replicate to
  # jackknife over for a domain that was never in the fit. This is an
  # existing Phase 3 estimation-core limitation, not something this phase
  # introduces; the codebook is written to match this reality (it claims
  # only the synthetic point estimate, not an MSE/CV, for these domains).
  expect_true(all(is.na(oos$model_mse)))

  diagnostics <- run_diagnostics(r, v)
  expect_true(diagnostics$bias_diagnostic$passes)
  expect_gt(diagnostics$efficiency_diagnostic$median_cv_reduction, sae_diagnostics_config$efficiency_gain_threshold)
  expect_false(diagnostics$verdict$leads_with_failure)
})

test_that("example_problematic_no_signal.csv: validates cleanly (fails DIAGNOSTICS, not intake) and the verdict LEADS WITH FAILURE", {
  d <- read_example("example_problematic_no_signal.csv")
  roles <- list(
    domain_id = "domain_id", direct_est = "direct_est", direct_var = "direct_var",
    n_domain = "n_domain", auxiliaries = "extension_staff"
  )
  v <- validate_data(d, roles, direct_var_input = "variance", aux_mode = "census")

  # The dataset must fail at diagnostics, not at intake -- a validation
  # failure here would mis-teach the very distinction this dataset exists
  # to make visible.
  expect_true(v$valid)
  expect_length(v$errors, 0)

  r <- fit_fh_standard(v)
  expect_true(r$converged)

  diagnostics <- run_diagnostics(r, v)
  expect_lt(diagnostics$efficiency_diagnostic$median_cv_reduction, sae_diagnostics_config$efficiency_gain_threshold)
  expect_true(diagnostics$verdict$leads_with_failure)
  expect_true(diagnostics$verdict$efficiency_negligible)
  expect_true("verdict_efficiency_negligible" %in% diagnostics$verdict$reasons)

  # Documented, verified-not-asserted teaching point (see the codebook):
  # the bias diagnostic alone does NOT catch this dataset's problem --
  # heavy shrinkage keeps the EBLUP close to the direct estimate. If this
  # ever stops being true, the codebook's specific claim about it is wrong
  # and must be corrected, not left to quietly mislead a trainee.
  expect_true(diagnostics$bias_diagnostic$passes)
})

test_that("all three example datasets are internally consistent with their own codebooks (auxiliary names, out-of-sample counts)", {
  census <- read_example("example_census_cereal_yield.csv")
  expect_setequal(
    names(census), c("domain_id", "direct_est", "direct_var", "n_domain", "cultivated_area_1000ha")
  )
  expect_equal(sum(is.na(census$direct_est)), 0)

  survey <- read_example("example_survey_livestock_me.csv")
  expect_setequal(
    names(survey), c("domain_id", "direct_est", "direct_var", "n_domain", "fodder_area_ha", "fodder_area_ha_var")
  )
  expect_equal(sum(is.na(survey$direct_est)), 12)
  expect_equal(sum(is.na(survey$fodder_area_ha)), 0) # the auxiliary must be present for every domain, in- or out-of-sample

  problematic <- read_example("example_problematic_no_signal.csv")
  expect_setequal(
    names(problematic), c("domain_id", "direct_est", "direct_var", "n_domain", "extension_staff")
  )
  expect_equal(sum(is.na(problematic$direct_est)), 0)
})
