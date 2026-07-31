# Correctness tests for fit_fh_spatial() (CLAUDE.md section A5.5, Phase S2 --
# docs/SEBLUP-PLAN.md). "It ran" and "it is correct" are different claims;
# the published-example reproduction below is the test that actually checks
# the second one. The permuted-W test is the single test whose failure most
# directly indicates a silently-wrong spatial fit: the published example
# alone cannot tell you whether THIS codebase's dispatch path performs the
# domain_id alignment step at all, only that the arithmetic is right when
# everything happens to already be in order.
#
# Deliberately not library(emdi)/library(spdep): app.R never attaches
# either (R/fct_fh_spatial.R and R/utils_spatial.R call them fully
# qualified), so this suite must not either -- the same test-environment-
# parity discipline test-estimate-fh-standard.R already follows.
data("eusilcA_popAgg", package = "emdi", envir = environment())
data("eusilcA_smpAgg", package = "emdi", envir = environment())
data("eusilcA_prox", package = "emdi", envir = environment())

# Tolerance rationale: identical to test-estimate-fh-standard.R's own
# reasoning (a deterministic call into the same published algorithm on the
# same data), applied here to the spatial case. 1e-4 is far tighter than
# the ~15.9-unit coefficient shift a correlation="no" defect produces on
# this exact data (verified directly, see the "rejects a real defect" test
# below) -- a tolerance loose enough to pass that mistake would not be
# doing its job; this one catches it comfortably.
published_tolerance <- 1e-4

# emdi's own documented spatial example (help(fh), Example 3) supplies
# eusilcA_prox as a plain 94x94 proximity matrix, positionally aligned to
# combine_data()'s row order -- it carries no domain-keyed dimnames at all.
# That is precisely the fragile-by-position input Invariant 3 exists to
# guard against, so this helper makes the keying explicit (attaching the
# real domain identifiers) rather than changing any value, producing a
# domain_id-keyed W equivalent to what a real user's coordinates/
# precomputed-W upload would produce.
#
# LOCALE-INVARIANT ANCHORING (CLAUDE.md section A5.5). The keying below is
# deliberately NOT combined_data$Domain. A CI failure (RSPM noble vs a
# Windows dev machine) traced the published-example and permuted-W tests
# both moving in lockstep to the same root cause: emdi::combine_data() is
# implemented via base merge(..., all = TRUE), which sorts its result by
# the Domain join key using the process's LC_COLLATE locale. Domain is a
# factor of accented, hyphenated Austrian district names (e.g.
# "Bruck-Muerzzuschlag" vs "Bruck an der Leitha"), and that pair's
# collation order genuinely differs across locales -- verified directly by
# forcing LC_COLLATE to several values on one machine and observing
# combine_data()'s row order change. Keying eusilcA_prox's dimnames to
# combined_data$Domain therefore silently relabels the SAME matrix
# differently per environment, which is Invariant 3's exact failure shape,
# introduced by this fixture rather than by the dispatch path (production
# code in R/fct_fh_spatial.R and R/utils_spatial.R is unaffected: it never
# sorts, it only match()es by identifier).
#
# ?eusilcA_prox documents the true, fixed correspondence: "the
# row-standardized proximities between the domains of the eusilcA_smpAgg
# data set" -- i.e. keyed to eusilcA_smpAgg$Domain's own stored row order,
# not to any runtime merge. Verified empirically before relying on it: (1)
# eusilcA_smpAgg$Domain's raw stored order is identical to
# eusilcA_popAgg$Domain's raw stored order, which is in turn identical to
# levels(eusilcA_popAgg$Domain) -- all three fixed at .rda serialisation
# time, unaffected by locale, since reading a factor back deserialises its
# levels rather than recomputing them; (2) keying w_keyed to
# eusilcA_smpAgg$Domain and running fit_fh_spatial() reproduces the
# IDENTICAL coefficients and spatial correlation under four distinct
# LC_COLLATE settings (a Windows en-GB default, "C", "en-US", and
# "German_Germany.utf8"), even though combined_data$Domain's own merge
# order verifiably DIFFERS from eusilcA_smpAgg$Domain's order under two of
# those four -- proof this anchor is correct, not merely
# stable-but-arbitrary. The reference values below are therefore
# unchanged from the locally-captured ones (this machine's default locale
# happens to already collate combine_data()'s merge to the same order as
# eusilcA_smpAgg$Domain, which is why they were never wrong here -- only
# fragile in how they were keyed), but they now hold in every environment.
combined_data <- emdi::combine_data(
  pop_data = eusilcA_popAgg, pop_domains = "Domain",
  smp_data = eusilcA_smpAgg, smp_domains = "Domain"
)
smp_domain_order <- as.character(eusilcA_smpAgg$Domain)
w_keyed <- as.matrix(eusilcA_prox)
dimnames(w_keyed) <- list(smp_domain_order, smp_domain_order)

mk_validated <- function(d, auxiliaries, aux_mode = "census", n_domain = NA_character_) {
  list(
    data = d,
    roles = list(domain_id = "Domain", direct_est = "Mean", direct_var = "Var_Mean",
                 n_domain = n_domain, auxiliaries = auxiliaries),
    direct_var_input = "variance", direct_var_values = d$Var_Mean,
    aux_mode = aux_mode, aux_variance_map = NULL,
    out_of_sample = is.na(d$Mean), n_in_sample = sum(!is.na(d$Mean)), n_out_of_sample = sum(is.na(d$Mean)),
    errors = list(), warnings = list(), valid = TRUE
  )
}

mk_spatial <- function(w, w_domain_ids) list(valid = TRUE, W = w, w_domain_ids = w_domain_ids)

coef_of <- function(result, term) result$coefficients$estimate[result$coefficients$term == term]

published_validated <- mk_validated(combined_data, c("cash", "self_empl"))
published_spatial <- mk_spatial(w_keyed, smp_domain_order)

# ---- Published-example reproduction: the correctness anchor ----------------

test_that("fit_fh_spatial reproduces emdi's own documented eusilcA_prox spatial example to the stated tolerance", {
  r <- fit_fh_spatial(published_validated, spatial = published_spatial, variance_method = "reml")

  expect_true(r$converged)
  # Reference values verified directly against a native call to
  # emdi::fh(correlation = "spatial", corMatrix = eusilcA_prox, ...), exactly
  # as documented in help(fh) Example 3 -- see docs/SEBLUP-PLAN.md Phase S2.
  expect_equal(coef_of(r, "(Intercept)"), 3091.104591, tolerance = published_tolerance)
  expect_equal(coef_of(r, "cash"), 1.054090, tolerance = published_tolerance)
  expect_equal(coef_of(r, "self_empl"), 1.766558, tolerance = published_tolerance)
  expect_equal(r$spatial_correlation, -0.3222727, tolerance = published_tolerance)
})

test_that("fit_fh_spatial REJECTS a real defect: correlation='no' (i.e. fit_fh_standard) does not reproduce the spatial reference", {
  # Demonstrates the published-example test is discriminating, not merely
  # "some coefficients came out": the standard (non-spatial) fit on the
  # identical data differs from the spatial reference by ~15.9 in the
  # intercept, far outside published_tolerance.
  r_std <- fit_fh_standard(published_validated, variance_method = "reml")
  expect_true(r_std$converged)
  expect_false(isTRUE(all.equal(coef_of(r_std, "(Intercept)"), 3091.104591, tolerance = published_tolerance)))
})

test_that("uniform result has the documented shape on success, plus the spatial-specific fields", {
  r <- fit_fh_spatial(published_validated, spatial = published_spatial, variance_method = "reml")
  expect_true(r$converged)
  expect_null(r$error)
  expect_setequal(
    names(r),
    c("method", "converged", "collapsed", "sigmau2", "spatial_correlation", "coefficients", "estimates",
      "variance_method", "mse_type", "n_in_sample", "n_out_of_sample", "warnings", "error", "emdi_fit")
  )
  expect_setequal(
    names(r$estimates),
    c("domain_id", "direct_est", "direct_mse", "direct_cv", "model_est", "model_mse", "model_cv",
      "out_of_sample", "has_mse")
  )
  expect_equal(r$method, "fh_spatial")
  expect_equal(r$mse_type, "analytical")
})

# ---- Invariant 3: alignment by domain_id, never row position --------------

test_that("Invariant 3: a permuted-but-complete W reproduces the SAME fit as the correctly-ordered W, proving alignment is applied", {
  # Re-keyed away from a hardcoded constant (CLAUDE.md section A5.5): the
  # published-example test above already anchors its own reference to a
  # locale-invariant domain order, but this test's PURPOSE is narrower and
  # more durable than that -- it exists to prove the dispatch path's own
  # alignment step (align_weights_to_data(), Invariant 3) is actually
  # exercised, independent of whatever the correct reference values happen
  # to be in any given environment. Comparing the permuted fit against a
  # live unpermuted fit computed in the SAME test run (rather than a
  # copy-pasted literal) makes this immune to environment/locale drift
  # forever, while remaining a genuine guard: if align_weights_to_data()
  # were removed from the dispatch path, the permuted W would be used
  # positionally, the permuted fit would diverge from the unpermuted one,
  # and the equality assertions below would fail. Verified directly by
  # temporarily stubbing out align_weights_to_data() in-session (no source
  # file touched) -- the permuted fit then differs from the unpermuted one
  # by ~6 in the intercept and ~0.05 in the spatial correlation, both far
  # outside published_tolerance, confirming this still fails red.
  r_unpermuted <- fit_fh_spatial(published_validated, spatial = published_spatial, variance_method = "reml")
  expect_true(r_unpermuted$converged)

  set.seed(99)
  perm <- sample(seq_len(nrow(w_keyed)))
  spatial_perm <- mk_spatial(w_keyed[perm, perm], smp_domain_order[perm])

  r_permuted <- fit_fh_spatial(published_validated, spatial = spatial_perm, variance_method = "reml")
  expect_true(r_permuted$converged)

  expect_equal(coef_of(r_permuted, "(Intercept)"), coef_of(r_unpermuted, "(Intercept)"), tolerance = published_tolerance)
  expect_equal(coef_of(r_permuted, "cash"), coef_of(r_unpermuted, "cash"), tolerance = published_tolerance)
  expect_equal(coef_of(r_permuted, "self_empl"), coef_of(r_unpermuted, "self_empl"), tolerance = published_tolerance)
  expect_equal(r_permuted$spatial_correlation, r_unpermuted$spatial_correlation, tolerance = published_tolerance)
})

test_that("Invariant 3: a W missing a domain present in the data fails with a translated, actionable error, not a raw one", {
  bad_ids <- as.character(combined_data$Domain)
  bad_ids[1] <- "NOT_A_REAL_DOMAIN"
  spatial_bad <- mk_spatial(`dimnames<-`(w_keyed, list(bad_ids, bad_ids)), bad_ids)

  r <- fit_fh_spatial(published_validated, spatial = spatial_bad, variance_method = "reml")
  expect_false(r$converged)
  expect_equal(r$error$rule, "fh_spatial_w_alignment_failed")
  expect_true(nzchar(r$error$key))
  msg <- format_issue(
    shiny.i18n::Translator$new(translation_json_path = testthat::test_path("..", "..", "inst", "i18n", "translations.json")),
    r$error
  )
  expect_true(grepl(as.character(combined_data$Domain)[1], msg, fixed = TRUE))
})

test_that("fit_fh_spatial requires a validated spatial input and fails legibly without one", {
  r <- fit_fh_spatial(published_validated, spatial = NULL)
  expect_false(r$converged)
  expect_equal(r$error$rule, "fh_spatial_missing_input")

  r2 <- fit_fh_spatial(published_validated, spatial = list(valid = FALSE))
  expect_false(r2$converged)
  expect_equal(r2$error$rule, "fh_spatial_missing_input")
})

# ---- Invariant 1: the out-of-sample / no-MSE contract (mandatory spatial-with-OOS fixture) --

test_that("Invariant 1: out-of-sample domains get a point estimate with has_mse=FALSE and NA MSE/CV; in-sample domains keep full MSE/CV", {
  set.seed(7)
  m <- 40
  xy <- cbind(stats::runif(m, 0, 10), stats::runif(m, 0, 10))
  ids <- paste0("D", seq_len(m))
  built <- build_spatial_weights(ids, xy[, 1], xy[, 2], method = "knn", k = 5)
  x1 <- stats::rnorm(m, 10, 2)
  u <- as.numeric(solve(diag(m) - 0.5 * built$W) %*% stats::rnorm(m, 0, 1))
  dv <- stats::runif(m, 0.3, 1.0)
  de <- 5 + 1 * x1 + u + stats::rnorm(m, 0, sqrt(dv))

  oos_idx <- sort(sample(seq_len(m), 8))
  de[oos_idx] <- NA
  dv[oos_idx] <- NA
  d <- data.frame(Domain = ids, Mean = de, Var_Mean = dv, x1 = x1, stringsAsFactors = FALSE)

  validated <- mk_validated(d, "x1")
  spatial <- mk_spatial(built$W, built$domain_ids)
  r <- fit_fh_spatial(validated, spatial = spatial)

  expect_true(r$converged)
  expect_equal(r$n_in_sample, 32L)
  expect_equal(r$n_out_of_sample, 8L)

  oos_rows <- r$estimates[r$estimates$out_of_sample, ]
  in_rows <- r$estimates[!r$estimates$out_of_sample, ]

  # The mandatory assertions: OOS domains carry NO MSE (Invariant 1) and
  # are explicitly flagged as such, not merely left NA to be inferred.
  expect_equal(nrow(oos_rows), 8L)
  expect_true(all(!oos_rows$has_mse))
  expect_true(all(is.na(oos_rows$model_mse)))
  expect_true(all(is.na(oos_rows$model_cv)))
  # But OOS domains DO get a synthetic point estimate.
  expect_true(all(!is.na(oos_rows$model_est)))

  # In-sample domains are unaffected: full MSE/CV as normal.
  expect_true(all(in_rows$has_mse))
  expect_true(all(!is.na(in_rows$model_mse)))
  expect_true(all(!is.na(in_rows$model_cv)))

  # A plain-language warning about the OOS MSE gap is surfaced on the result.
  expect_true(any(vapply(r$warnings, function(w) w$rule == "fh_spatial_oos_no_mse", logical(1))))
})

test_that("no out-of-sample domains -> no OOS warning, and has_mse is TRUE everywhere", {
  r <- fit_fh_spatial(published_validated, spatial = published_spatial, variance_method = "reml")
  expect_true(all(r$estimates$has_mse))
  expect_false(any(vapply(r$warnings, function(w) w$rule == "fh_spatial_oos_no_mse", logical(1))))
})

# ---- Invariant 2: the method space (spatial + measurement-error is blocked) --

test_that("Invariant 2: the spatial+measurement-error combination is blocked with a clear translated message, not emdi's raw error", {
  validated_me <- mk_validated(combined_data, c("cash", "self_empl"), aux_mode = "survey")
  r <- fit_fh_spatial(validated_me, spatial = published_spatial, variance_method = "reml")

  expect_false(r$converged)
  expect_equal(r$error$rule, "fh_spatial_me_conflict")
  msg <- format_issue(
    shiny.i18n::Translator$new(translation_json_path = testthat::test_path("..", "..", "inst", "i18n", "translations.json")),
    r$error
  )
  # Offers both valid alternatives, per the invariant's own wording.
  expect_true(grepl("census", msg, ignore.case = TRUE))
  expect_true(grepl("measurement-error", msg, ignore.case = TRUE))
})

# ---- Degenerate cases (CLAUDE.md section A11) -------------------------------

test_that("fit_fh_spatial accepts every advertised (spatial-supported) variance_method without erroring", {
  for (vm in sae_estimation_config$spatial_variance_methods) {
    r <- fit_fh_spatial(published_validated, spatial = published_spatial, variance_method = vm)
    expect_true(r$converged, info = vm)
    expect_equal(r$variance_method, vm, info = vm)
  }
})

test_that("fit_fh_spatial rejects an unsupported variance_method with a translated error, not a raw one", {
  r <- fit_fh_spatial(published_validated, spatial = published_spatial, variance_method = "reblup")
  expect_false(r$converged)
  expect_equal(r$error$rule, "fh_spatial_bad_variance_method")
})

test_that("fit_fh_spatial rejects the adjusted REML/ML variants for spatial mode, matching emdi's own explicit guard", {
  # Verified empirically, not assumed: emdi::fh() itself refuses
  # method %in% c("amrl","ampl","amrl_yl","ampl_yl") when correlation =
  # "spatial", with the explicit message "For the adjusted variance
  # estimation methods, it is not possible to incorporate a correlation
  # structure... only 'reml' and 'ml' variance estimation methods are
  # allowed" -- these ARE valid for the standard model
  # (standard_variance_methods) but must not be for spatial, so this
  # asserts the app surfaces its own translated refusal rather than
  # emdi's raw one, exactly the Invariant 2 pattern applied to a second,
  # independently-discovered method-space restriction.
  adjusted_variants <- setdiff(sae_estimation_config$standard_variance_methods, sae_estimation_config$spatial_variance_methods)
  expect_true(length(adjusted_variants) > 0) # sanity: the restriction is real, not vacuous
  for (vm in adjusted_variants) {
    r <- fit_fh_spatial(published_validated, spatial = published_spatial, variance_method = vm)
    expect_false(r$converged, info = vm)
    expect_equal(r$error$rule, "fh_spatial_bad_variance_method", info = vm)
  }
})

test_that("degenerate case: a near-zero random-effect variance fails gracefully (translated error), not with a raw LAPACK message", {
  # Verified empirically across several constructions (shrinking the true
  # signal, and separately scaling sampling variance up by orders of
  # magnitude): unlike the standard model, driving sigmau2 toward the
  # sigmau2_collapse_ratio boundary for the SPATIAL model does not
  # converge to a graceful "collapsed" state -- it hits a genuine LAPACK
  # singularity ("system is exactly singular") first, because the spatial
  # correlation parameter becomes unidentifiable exactly at that boundary.
  # This is not a defect to work around: failing loudly here is the
  # correct principle-1 behaviour for a genuinely near-unidentifiable fit,
  # and this test asserts the app surfaces it as a translated,
  # actionable message rather than letting the raw LAPACK error through.
  set.seed(1)
  n <- 30
  xy <- cbind(seq_len(n), sin(seq_len(n)))
  ids <- paste0("D", seq_len(n))
  built <- build_spatial_weights(ids, xy[, 1], xy[, 2], method = "knn", k = 3)
  cash <- seq(1000, 5000, length.out = n)
  synth <- data.frame(Domain = ids, Cash = cash, Mean = 100 + 2 * cash + stats::rnorm(n, 0, 0.001),
                      Var_Mean = rep(1, n), stringsAsFactors = FALSE)

  r <- fit_fh_spatial(mk_validated(synth, "Cash"), spatial = mk_spatial(built$W, built$domain_ids))
  expect_false(r$converged)
  expect_equal(r$error$rule, "fh_spatial_non_convergence")
  expect_true(nzchar(r$error$key))
  expect_null(r$estimates)
})

test_that("degenerate case: a single auxiliary fits normally", {
  r <- fit_fh_spatial(mk_validated(combined_data, "cash"), spatial = published_spatial, variance_method = "reml")
  expect_true(r$converged)
  expect_equal(nrow(r$coefficients), 2) # intercept + one auxiliary
})

test_that("degenerate case: all domains out-of-sample fails gracefully, not with a raw error", {
  set.seed(1)
  m <- 20
  xy <- cbind(stats::runif(m, 0, 10), stats::runif(m, 0, 10))
  ids <- paste0("D", seq_len(m))
  built <- build_spatial_weights(ids, xy[, 1], xy[, 2], method = "knn", k = 5)
  d <- data.frame(Domain = ids, Mean = NA_real_, Var_Mean = NA_real_,
                  Cash = stats::rnorm(m, 5000, 500), stringsAsFactors = FALSE)

  r <- fit_fh_spatial(mk_validated(d, "Cash"), spatial = mk_spatial(built$W, built$domain_ids))
  expect_false(r$converged)
  expect_null(r$estimates)
})

test_that("degenerate case: an in-sample domain orphaned by out-of-sample subsetting fails with a translated, actionable error", {
  # Invariant 3's subsetting corollary (docs/SEBLUP-PLAN.md, discovered
  # during Phase S1 test development): if every one of an in-sample
  # domain's spatial neighbours is out-of-sample, subsetting W to the
  # in-sample set alone leaves that domain with zero neighbours -- a
  # genuinely orphaned row, not a data-entry mistake. This must fail
  # legibly, not silently return a broken (non-row-summing) fit.
  set.seed(3)
  m <- 30
  xy <- cbind(stats::runif(m, 0, 10), stats::runif(m, 0, 10))
  ids <- paste0("D", seq_len(m))
  built <- build_spatial_weights(ids, xy[, 1], xy[, 2], method = "knn", k = 5)
  neighbours_of_1 <- built$domain_ids[built$W[1, ] > 0]

  de <- stats::rnorm(m, 10, 2)
  dv <- stats::runif(m, 0.3, 1.0)
  oos_ids <- neighbours_of_1 # every neighbour of domain 1 goes out-of-sample
  d <- data.frame(Domain = ids, Mean = de, Var_Mean = dv, Cash = stats::rnorm(m, 10, 2), stringsAsFactors = FALSE)
  d$Mean[d$Domain %in% oos_ids] <- NA
  d$Var_Mean[d$Domain %in% oos_ids] <- NA

  r <- fit_fh_spatial(mk_validated(d, "Cash"), spatial = mk_spatial(built$W, built$domain_ids))
  expect_false(r$converged)
  expect_equal(r$error$rule, "fh_spatial_w_subset_failed")
  msg <- format_issue(
    shiny.i18n::Translator$new(translation_json_path = testthat::test_path("..", "..", "inst", "i18n", "translations.json")),
    r$error
  )
  expect_true(grepl(ids[1], msg, fixed = TRUE))
})
