#!/usr/bin/env Rscript
# Generates a >=200-domain ME-mode-with-out-of-sample dataset used ONLY for
# the Phase 8 Gate 0 rendered-responsiveness measurement (CLAUDE.md Part B,
# Phase 8; A8's "responsive on a dataset of at least 200 domains" bar). Not
# one of the Phase 7 bundled teaching datasets (inst/extdata/) -- this is a
# scale-testing fixture, kept in docs/phase-8/ as evidence, not shipped in
# the app bundle. Deterministic (seeded) so the timing run is reproducible.
#
# Shape mirrors inst/extdata/example_survey_livestock_me.csv (ME mode, paired
# auxiliary variance column, out-of-sample domains) because that is the
# project's primary use case (CLAUDE.md A11) and the one Gate 1 must also
# exercise -- testing responsiveness on the easy standard-FH case would not
# prove the dashboard is usable for the scenario that matters.
#
# Usage: Rscript docs/phase-8/generate_scale_fixture.R

out_path <- "docs/phase-8/scale_fixture_me_oos_250.csv"

set.seed(808)
m <- 250
domain_id <- sprintf("District_%03d", seq_len(m))
n_domain <- sample(20:90, m, replace = TRUE)

fodder_area_true <- round(stats::rlnorm(m, meanlog = log(8), sdlog = 0.45), 2)
fodder_area_var <- round((fodder_area_true * 0.18)^2 * stats::runif(m, 0.7, 1.3), 3)
fodder_area_ha <- round(fodder_area_true + stats::rnorm(m, 0, sqrt(fodder_area_var)), 2)

true_herd_size <- 3.2 + 0.9 * fodder_area_true
u <- stats::rnorm(m, 0, 1.1)
direct_var <- round((50 / n_domain) * stats::runif(m, 0.8, 1.2), 4)
e <- stats::rnorm(m, 0, sqrt(direct_var))
direct_est <- round(true_herd_size + u + e, 2)

# ~15% out-of-sample, matching the Phase 7 ME fixture's proportion.
out_of_sample_idx <- sort(sample(seq_len(m), size = round(0.15 * m)))
direct_est[out_of_sample_idx] <- NA
direct_var[out_of_sample_idx] <- NA

df <- data.frame(
  domain_id = domain_id, direct_est = direct_est, direct_var = direct_var,
  n_domain = n_domain, fodder_area_ha = fodder_area_ha, fodder_area_ha_var = fodder_area_var,
  stringsAsFactors = FALSE
)

utils::write.csv(df, out_path, row.names = FALSE, na = "")
cat(sprintf(
  "Wrote %s (%d rows, %d out-of-sample)\n",
  out_path, nrow(df), length(out_of_sample_idx)
))
