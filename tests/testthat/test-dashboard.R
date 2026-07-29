# Correctness tests for R/fct_dashboard.R (CLAUDE.md section A8, Phase 6).
#
# THE KEY TEST is "compute_flagged_domains flags every planted problem
# domain with exactly the correct reason(s), and does not over-flag a
# clean domain" below. CLAUDE.md's Phase 6 opener is explicit that a panel
# which flags some-but-not-all planted domains, or flags with a generic
# reason, fails the training purpose this phase exists for -- so this test
# asserts each planted domain's exact reason set with expect_setequal(),
# not merely that the panel is non-empty or that a count matches.

mk_estimates <- function() {
  # Six planted domains, one of each flag type plus a clean control and a
  # combination case -- deliberately not just "does the panel contain
  # something", per the KEY TEST's requirement that every reason is
  # individually correct.
  data.frame(
    domain_id = c("OOS1", "HICV1", "INFL1", "DIV1", "CLEAN1", "COMBO1"),
    direct_est = c(NA, 100, 100, 100, 100, 100),
    direct_mse = c(NA, 25, 25, 25, 25, 25),
    direct_cv = c(NA, 0.05, 0.05, 0.05, 0.05, 0.05),
    model_est = c(50, 101, 99, 140, 101, 110),
    model_mse = c(4, 4, 4, 4, 4, 4),
    model_cv = c(0.05, 0.50, 0.05, 0.05, 0.05, 0.50),
    out_of_sample = c(TRUE, FALSE, FALSE, FALSE, FALSE, FALSE),
    stringsAsFactors = FALSE
  )
}

mk_quality <- function(est) {
  data.frame(
    domain_id = est$domain_id,
    model_cv = est$model_cv,
    out_of_sample = est$out_of_sample,
    quality_class = ifelse(
      is.na(est$model_cv), "quality_unknown",
      ifelse(est$model_cv > 0.33, "quality_not_recommended", "quality_publishable")
    ),
    stringsAsFactors = FALSE
  )
}

mk_result_and_diagnostics <- function() {
  est <- mk_estimates()
  quality <- mk_quality(est)
  list(
    result = list(estimates = est),
    diagnostics = list(
      quality = quality,
      model_diagnostics = list(influential_domains = c("INFL1", "COMBO1"))
    )
  )
}

# ---- compute_flagged_domains: THE KEY TEST ----------------------------------

test_that("compute_flagged_domains flags every planted problem domain with exactly the correct reason(s), and does not over-flag a clean domain", {
  fx <- mk_result_and_diagnostics()
  flagged <- compute_flagged_domains(fx$result, fx$diagnostics)

  by_domain <- function(id) flagged$reasons[flagged$domain_id == id][[1]]

  expect_setequal(by_domain("OOS1"), "flag_out_of_sample")
  expect_setequal(by_domain("HICV1"), "flag_high_cv")
  expect_setequal(by_domain("INFL1"), "flag_high_influence")
  expect_setequal(by_domain("DIV1"), "flag_large_divergence")
  expect_setequal(by_domain("COMBO1"), c("flag_high_cv", "flag_high_influence"))

  # The clean control must carry no reasons at all -- a panel that flags
  # everything trivially "catches" every planted domain too, so a suite
  # that only checked the planted domains would not actually prove the
  # panel discriminates.
  expect_length(by_domain("CLEAN1"), 0)

  expect_equal(flagged$any_flag[flagged$domain_id == "CLEAN1"], FALSE)
  expect_true(all(flagged$any_flag[flagged$domain_id %in% c("OOS1", "HICV1", "INFL1", "DIV1", "COMBO1")]))

  # Individual flag columns, checked directly (not only via `reasons`),
  # since the flagged-domains panel and the other views (table row
  # styling, scatter colouring) read these columns independently.
  expect_true(flagged$flag_out_of_sample[flagged$domain_id == "OOS1"])
  expect_false(flagged$flag_high_cv[flagged$domain_id == "OOS1"])
  expect_false(flagged$flag_high_influence[flagged$domain_id == "OOS1"])
  expect_false(flagged$flag_large_divergence[flagged$domain_id == "OOS1"])

  expect_true(flagged$flag_high_cv[flagged$domain_id == "HICV1"])
  expect_false(flagged$flag_out_of_sample[flagged$domain_id == "HICV1"])
  expect_false(flagged$flag_high_influence[flagged$domain_id == "HICV1"])
  expect_false(flagged$flag_large_divergence[flagged$domain_id == "HICV1"])

  expect_true(flagged$flag_high_influence[flagged$domain_id == "INFL1"])
  expect_false(flagged$flag_out_of_sample[flagged$domain_id == "INFL1"])
  expect_false(flagged$flag_high_cv[flagged$domain_id == "INFL1"])
  expect_false(flagged$flag_large_divergence[flagged$domain_id == "INFL1"])

  expect_true(flagged$flag_large_divergence[flagged$domain_id == "DIV1"])
  expect_false(flagged$flag_out_of_sample[flagged$domain_id == "DIV1"])
  expect_false(flagged$flag_high_cv[flagged$domain_id == "DIV1"])
  expect_false(flagged$flag_high_influence[flagged$domain_id == "DIV1"])
})

test_that("divergence is NA (never flagged) for out-of-sample domains, which have no direct estimate to diverge from", {
  fx <- mk_result_and_diagnostics()
  flagged <- compute_flagged_domains(fx$result, fx$diagnostics)
  expect_true(is.na(flagged$divergence[flagged$domain_id == "OOS1"]))
  expect_false(flagged$flag_large_divergence[flagged$domain_id == "OOS1"])
})

test_that("the divergence threshold is configurable, not hard-coded", {
  fx <- mk_result_and_diagnostics()
  strict_config <- sae_diagnostics_config
  strict_config$divergence_flag_threshold <- 0.001
  flagged <- compute_flagged_domains(fx$result, fx$diagnostics, strict_config)
  # CLEAN1's model_est (101) vs direct_est (100) is a 1% divergence --
  # invisible at the default 25% threshold, caught at a 0.1% threshold.
  expect_true(flagged$flag_large_divergence[flagged$domain_id == "CLEAN1"])
})

test_that("the high-CV flag uses the not-recommended-for-publication threshold, not the caution threshold", {
  est <- mk_estimates()
  est$model_cv[est$domain_id == "HICV1"] <- 0.25 # publish-with-caution band, not not-recommended
  quality <- mk_quality(est)
  quality$model_cv[quality$domain_id == "HICV1"] <- 0.25
  quality$quality_class[quality$domain_id == "HICV1"] <- "quality_caution"
  diagnostics <- list(quality = quality, model_diagnostics = list(influential_domains = character(0)))
  flagged <- compute_flagged_domains(list(estimates = est), diagnostics)
  expect_false(flagged$flag_high_cv[flagged$domain_id == "HICV1"])
})

# ---- build_estimates_table ---------------------------------------------------

test_that("build_estimates_table joins quality_class onto the raw estimates by domain_id", {
  fx <- mk_result_and_diagnostics()
  t <- build_estimates_table(fx$result, fx$diagnostics$quality)
  expect_equal(t$quality_class[t$domain_id == "OOS1"], "quality_publishable")
  expect_equal(t$quality_class[t$domain_id == "HICV1"], "quality_not_recommended")
  expect_equal(nrow(t), nrow(fx$result$estimates))
})

# ---- compute_ranking_stability -------------------------------------------

test_that("compute_ranking_stability ranks in-sample domains only, rank 1 for the highest estimate", {
  result <- list(estimates = data.frame(
    domain_id = c("A", "B", "C", "OOS"),
    direct_est = c(10, 30, 20, NA),
    model_est = c(15, 25, 20, 5),
    out_of_sample = c(FALSE, FALSE, FALSE, TRUE),
    stringsAsFactors = FALSE
  ))
  r <- compute_ranking_stability(result)
  expect_equal(nrow(r), 3)
  expect_false("OOS" %in% r$domain_id)
  expect_equal(r$direct_rank[r$domain_id == "B"], 1)
  expect_equal(r$direct_rank[r$domain_id == "A"], 3)
  expect_equal(r$model_rank[r$domain_id == "B"], 1)
  expect_equal(r$model_rank[r$domain_id == "A"], 3)
  # A rises from rank 3 (direct) to rank 3 (model): no change here, but B
  # and C swap only if their model estimates cross -- assert the identity
  # rank_change = direct_rank - model_rank holds for every row.
  expect_equal(r$rank_change, r$direct_rank - r$model_rank)
})

# ---- join_map_data ----------------------------------------------------------

test_that("join_map_data left-joins by the user-selected boundary column, keeping every boundary row", {
  boundary <- data.frame(area_code = c("D1", "D2", "D3"), area_name = c("North", "South", "East"), stringsAsFactors = FALSE)
  values <- data.frame(domain_id = c("D1", "D2"), model_est = c(10, 20), stringsAsFactors = FALSE)
  merged <- join_map_data(boundary, "area_code", values)
  expect_equal(nrow(merged), 3)
  expect_equal(merged$model_est[merged$area_code == "D1"], 10)
  expect_equal(merged$model_est[merged$area_code == "D2"], 20)
  expect_true(is.na(merged$model_est[merged$area_code == "D3"]))
})

test_that("join_map_data errors clearly when the selected join column does not exist", {
  boundary <- data.frame(other_col = "x", stringsAsFactors = FALSE)
  values <- data.frame(domain_id = "x", model_est = 1, stringsAsFactors = FALSE)
  expect_error(join_map_data(boundary, "area_code", values))
})

# ---- dashboard_flag_reason_label / dashboard_quality_label -------------------

# ---- Scale (CLAUDE.md section A8: "responsive on a dataset of at least
# 200 domains") -----------------------------------------------------------

test_that("the dashboard's data-preparation functions handle 250 domains without error and in reasonable time", {
  # This proves the pure-R data-preparation layer scales; it cannot, on
  # its own, prove the *rendered* DT/plotly views stay responsive in a
  # real (or WebAssembly) browser at this size -- that requires an actual
  # browser session, which is outside what this test can exercise. See
  # the Phase 6 handover notes for what still needs a manual/CI browser
  # check before this claim extends to the rendered UI.
  set.seed(11)
  m <- 250
  domain_id <- sprintf("D%04d", seq_len(m))
  direct_est <- stats::rnorm(m, 100, 20)
  model_est <- direct_est + stats::rnorm(m, 0, 5)
  out_of_sample <- rep(FALSE, m)
  out_of_sample[1:10] <- TRUE
  direct_est[out_of_sample] <- NA
  est <- data.frame(
    domain_id = domain_id, direct_est = direct_est, direct_mse = rep(25, m), direct_cv = rep(0.1, m),
    model_est = model_est, model_mse = rep(9, m), model_cv = stats::runif(m, 0.05, 0.5),
    out_of_sample = out_of_sample, stringsAsFactors = FALSE
  )
  quality <- data.frame(
    domain_id = domain_id, model_cv = est$model_cv, out_of_sample = out_of_sample,
    quality_class = ifelse(est$model_cv > 0.33, "quality_not_recommended", "quality_publishable"),
    stringsAsFactors = FALSE
  )
  diagnostics <- list(quality = quality, model_diagnostics = list(influential_domains = domain_id[1:5]))
  result <- list(estimates = est)

  elapsed <- system.time({
    table <- build_estimates_table(result, quality)
    flagged <- compute_flagged_domains(result, diagnostics)
    ranking <- compute_ranking_stability(result)
  })

  expect_equal(nrow(table), m)
  expect_equal(nrow(flagged), m)
  expect_equal(nrow(ranking), m - 10)
  expect_lt(elapsed[["elapsed"]], 2)
})

test_that("every flag reason code and quality class code has a translated label", {
  i18n_stub <- list(t = function(x) x)
  codes <- c("flag_out_of_sample", "flag_high_cv", "flag_high_influence", "flag_large_divergence")
  labels <- vapply(codes, dashboard_flag_reason_label, character(1), i18n = i18n_stub)
  expect_false(any(labels %in% codes)) # the code itself must never leak through untranslated

  quality_codes <- c("quality_publishable", "quality_caution", "quality_not_recommended", "quality_unknown")
  quality_labels <- vapply(quality_codes, dashboard_quality_label, character(1), i18n = i18n_stub)
  expect_false(any(quality_labels %in% quality_codes))
})
