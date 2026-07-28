# Correctness tests for fit_fh_me() and build_ci_array() (CLAUDE.md section
# A5.2). The Ci-structure test and the published-example reproduction are
# this file's two correctness anchors, for different reasons: the structure
# test guards the array's *shape* (dimensions, intercept padding,
# off-diagonal zeros); the published-example test guards its *content*
# actually producing the right numbers. A Ci array can have perfect shape
# and still hold a value in the wrong cell -- only the numerical
# reproduction test would catch that, which is why both exist.

# Deliberately not library(emdi): see the matching comment in
# test-estimate-fh-standard.R.
data("eusilcA_smpAgg", package = "emdi", envir = environment())

published_tolerance <- 1e-4 # see tests/testthat/test-estimate-fh-standard.R for the rationale

mk_validated_me <- function(d, auxiliaries, aux_variance_map, n_domain = NA_character_) {
  list(
    data = d,
    roles = list(domain_id = "Domain", direct_est = "Mean", direct_var = "Var_Mean",
                 n_domain = n_domain, auxiliaries = auxiliaries),
    direct_var_input = "variance", direct_var_values = d$Var_Mean,
    aux_mode = "survey", aux_variance_map = aux_variance_map,
    out_of_sample = is.na(d$Mean), n_in_sample = sum(!is.na(d$Mean)), n_out_of_sample = sum(is.na(d$Mean)),
    errors = list(), warnings = list(), valid = TRUE
  )
}

coef_of <- function(result, term) result$coefficients$estimate[result$coefficients$term == term]

# ---- Dedicated Ci-structure test (CLAUDE.md section A11) -------------------

test_that("build_ci_array has dimension order (p+1) x (p+1) x m", {
  aux_mat <- matrix(c(1.1, 2.2, 3.3, 10, 20, 30), nrow = 3, ncol = 2) # m=3 domains, p=2 auxiliaries
  Ci <- build_ci_array(aux_mat) # nolint: object_name_linter.
  expect_identical(dim(Ci), c(3L, 3L, 3L))
})

test_that("build_ci_array pads the intercept at [1, 1, i] with zero for every domain", {
  aux_mat <- matrix(c(1.1, 2.2, 3.3, 10, 20, 30), nrow = 3, ncol = 2)
  Ci <- build_ci_array(aux_mat) # nolint: object_name_linter.
  expect_true(all(Ci[1, 1, ] == 0))
})

test_that("build_ci_array leaves every off-diagonal entry as an explicit zero, not NA", {
  aux_mat <- matrix(c(1.1, 2.2, 3.3, 10, 20, 30), nrow = 3, ncol = 2)
  Ci <- build_ci_array(aux_mat) # nolint: object_name_linter.
  off_diagonal_positions <- list(c(1, 2), c(2, 1), c(1, 3), c(3, 1), c(2, 3), c(3, 2))
  for (pos in off_diagonal_positions) {
    vals <- Ci[pos[1], pos[2], ]
    expect_true(all(vals == 0), info = paste(pos, collapse = ","))
    expect_false(anyNA(vals), info = paste(pos, collapse = ","))
  }
})

test_that("build_ci_array places auxiliary j's variance on diagonal [j+1, j+1, i], matching the input exactly", {
  aux_mat <- matrix(c(1.1, 2.2, 3.3, 10, 20, 30), nrow = 3, ncol = 2)
  Ci <- build_ci_array(aux_mat) # nolint: object_name_linter.
  expect_identical(Ci[2, 2, ], aux_mat[, 1])
  expect_identical(Ci[3, 3, ], aux_mat[, 2])
})

test_that("build_ci_array generalises correctly beyond a single auxiliary (p = 3)", {
  aux_mat <- matrix(1:12, nrow = 4, ncol = 3) * 1.0
  Ci <- build_ci_array(aux_mat) # nolint: object_name_linter.
  expect_identical(dim(Ci), c(4L, 4L, 4L))
  for (j in 1:3) expect_identical(Ci[j + 1, j + 1, ], aux_mat[, j])
  # every cell not on one of the three placed diagonals, and not the padded
  # intercept, is still an explicit zero
  for (i in seq_len(4)) {
    slice <- Ci[, , i]
    diag_expected <- c(0, aux_mat[i, ])
    expect_identical(diag(slice), diag_expected)
    expect_true(all(slice[upper.tri(slice)] == 0))
    expect_true(all(slice[lower.tri(slice)] == 0))
  }
})

test_that("build_ci_array refuses NA input rather than silently building an unusable array", {
  aux_mat <- matrix(c(1, NA, 3), nrow = 3, ncol = 1)
  expect_error(build_ci_array(aux_mat))
})

# ---- Published-example reproduction: the correctness anchor ---------------

test_that("fit_fh_me reproduces emdi's own Ybarra-Lohr eusilcA_smpAgg example to the stated tolerance", {
  validated <- mk_validated_me(eusilcA_smpAgg, "Cash", list(Cash = "Var_Cash"))
  r <- fit_fh_me(validated)

  expect_true(r$converged)
  expect_false(r$collapsed)

  # Reference values verified in the Phase 0 feasibility spike (bit-identical
  # native R vs. WebAssembly at the time) -- see docs/phase-0/RECOMMENDATION.md.
  expect_equal(coef_of(r, "(Intercept)"), 0.000908531, tolerance = published_tolerance)
  expect_equal(coef_of(r, "Cash"), 1.507169594, tolerance = published_tolerance)
  expect_equal(r$sigmau2, 42938143, tolerance = published_tolerance)
})

test_that("fit_fh_me's uniform result has the same shape as fit_fh_standard's", {
  r <- fit_fh_me(mk_validated_me(eusilcA_smpAgg, "Cash", list(Cash = "Var_Cash")))
  expect_true(r$converged)
  expect_setequal(
    names(r),
    c("method", "converged", "collapsed", "sigmau2", "coefficients", "estimates",
      "variance_method", "mse_type", "n_in_sample", "n_out_of_sample", "warnings", "error", "emdi_fit")
  )
  expect_equal(r$method, "fh_me")
  expect_equal(r$variance_method, "me")
  expect_equal(r$mse_type, "jackknife")
})

test_that("fit_fh_me exposes real per-domain progress via progress_callback", {
  calls <- list()
  cb <- function(current, total) calls[[length(calls) + 1]] <<- c(current, total)
  r <- fit_fh_me(mk_validated_me(eusilcA_smpAgg, "Cash", list(Cash = "Var_Cash")), progress_callback = cb)
  expect_true(r$converged)
  expect_equal(length(calls), r$n_in_sample)
  expect_identical(calls[[1]], c(1L, as.integer(r$n_in_sample)))
  expect_identical(calls[[length(calls)]], c(as.integer(r$n_in_sample), as.integer(r$n_in_sample)))
})

# ---- The out-of-sample Ci precondition, found empirically during Phase 3 --

test_that("fit_fh_me refuses (translated error) when an out-of-sample domain's auxiliary variance is missing", {
  d <- eusilcA_smpAgg
  oos_rows <- 1:3
  d$Mean[oos_rows] <- NA
  d$Var_Mean[oos_rows] <- NA
  d$Var_Cash[oos_rows] <- NA # the specific condition that must be refused, not guessed

  r <- fit_fh_me(mk_validated_me(d, "Cash", list(Cash = "Var_Cash")))
  expect_false(r$converged)
  expect_equal(r$error$rule, "fh_me_missing_variance_for_domain")
  expect_equal(r$error$params[[2]], 3)
})

test_that("fit_fh_me succeeds when out-of-sample domains DO have their auxiliary variance present", {
  d <- eusilcA_smpAgg
  oos_rows <- 1:3
  d$Mean[oos_rows] <- NA
  d$Var_Mean[oos_rows] <- NA
  # Var_Cash deliberately left populated for the out-of-sample rows.

  r <- fit_fh_me(mk_validated_me(d, "Cash", list(Cash = "Var_Cash")))
  expect_true(r$converged)
  expect_equal(r$n_out_of_sample, 3)
  expect_equal(r$n_in_sample, 91)
})

test_that("fit_fh_me refuses (translated error) when an auxiliary has no pairing at all", {
  r <- fit_fh_me(mk_validated_me(eusilcA_smpAgg, "Cash", list(Cash = NA_character_)))
  expect_false(r$converged)
  expect_equal(r$error$rule, "fh_me_missing_pairing")
})

# ---- Degenerate cases specific to the ME model ------------------------------

test_that("degenerate case: negative auxiliary variance still lets emdi::fh(method = \"me\") run (Phase 2 blocks this at intake, this just documents the estimator's own behaviour)", {
  d <- eusilcA_smpAgg
  d$Var_Cash[1] <- -100
  r <- fit_fh_me(mk_validated_me(d, "Cash", list(Cash = "Var_Cash")))
  # Not asserting convergence either way here -- only that a bad Ci value
  # never crashes the wrapper with a raw, untranslated error.
  expect_false(inherits(r, "error") || inherits(r, "condition"))
  if (!r$converged) expect_type(r$error$key, "character")
})

test_that("degenerate case: perfectly collinear auxiliaries produce a translated ME non-convergence error", {
  d <- eusilcA_smpAgg
  d$Cash2 <- d$Cash * 2
  d$Var_Cash2 <- d$Var_Cash * 4
  r <- fit_fh_me(mk_validated_me(d, c("Cash", "Cash2"), list(Cash = "Var_Cash", Cash2 = "Var_Cash2")))
  expect_false(r$converged)
  expect_equal(r$error$rule, "fh_me_non_convergence")
})
