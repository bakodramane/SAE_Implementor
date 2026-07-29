#!/usr/bin/env Rscript
# Generates the three bundled example datasets required by CLAUDE.md Part B,
# Phase 7. Seeded and deterministic -- re-running this script reproduces
# byte-identical CSVs (modulo floating-point printing), so the datasets'
# properties are not accidental and can be regenerated if ever needed.
#
# This script only builds base-R synthetic data and writes CSVs; it does not
# call any application function, so it needs no entry in
# tools/ci_dependencies.R (that file governs app.R/R/*.R only, per its own
# header). The corresponding *claims* about what each dataset demonstrates
# are verified separately and empirically, against the real pipeline
# functions (validate_data(), fit_fh_standard(), fit_fh_me(),
# run_diagnostics()), in tests/testthat/test-example-datasets.R -- run this
# generator, then that test, whenever these datasets change.
#
# Usage: Rscript inst/extdata/generate_examples.R  (run from the repository root)

out_dir <- "inst/extdata"
stopifnot(dir.exists(out_dir))

district_names <- c(
  "Amaru", "Balenga", "Chira", "Dombe", "Ezenwa", "Faro", "Gishwati", "Hombe",
  "Ikara", "Jengo", "Kagoma", "Luvua", "Mvomero", "Nachingwea", "Obudu",
  "Pende", "Qango", "Rukiga", "Sango", "Tandala", "Ubunye", "Vunda", "Waga",
  "Xhora", "Yendi", "Zonkwa", "Amboko", "Bwiza", "Chibuto", "Dagoretti",
  "Enyimba", "Funtua", "Gwadabawa", "Hoima", "Isale", "Jinja", "Kilolo",
  "Lomahasha", "Mvurwi", "Nanyuki", "Oyam", "Pujehun", "Quelimane",
  "Rutshuru", "Segou", "Tsholotsho", "Ubombo", "Vwawa", "Wukari", "Yabelo",
  "Zaria"
)

# ---------------------------------------------------------------------------
# Dataset 1: clean census-auxiliary case (standard Fay-Herriot).
#
# Theme: district-level average cereal yield (kg/ha) from an agricultural
# household survey (direct_est/direct_var), with cultivated cereal area
# (thousand ha) from the national agricultural census as the auxiliary --
# known exactly, no measurement error, so the standard FH model applies
# (CLAUDE.md section A5.1). Every district is in-sample; the teaching point
# is the clean, single-mode case with a genuinely useful auxiliary.
# ---------------------------------------------------------------------------
generate_census_cereal_yield <- function() {
  # seed/sd/variance-scale combination empirically tuned (not guessed) so
  # that this dataset actually passes both diagnostics when run through
  # the real pipeline -- see tests/testthat/test-example-datasets.R, which
  # re-verifies this on every run rather than trusting this comment.
  set.seed(111)
  m <- 45
  domain_id <- district_names[seq_len(m)]
  n_domain <- sample(20:80, m, replace = TRUE)

  cultivated_area_1000ha <- round(stats::rlnorm(m, meanlog = log(12), sdlog = 0.5), 2)
  true_yield <- 900 + 55 * cultivated_area_1000ha
  u <- stats::rnorm(m, 0, 210) # genuine between-district variation the auxiliary does not capture
  direct_var <- round((1200000 / n_domain) * stats::runif(m, 0.8, 1.2), 1)
  e <- stats::rnorm(m, 0, sqrt(direct_var))
  direct_est <- round(true_yield + u + e, 1)

  data.frame(
    domain_id = domain_id, direct_est = direct_est, direct_var = direct_var,
    n_domain = n_domain, cultivated_area_1000ha = cultivated_area_1000ha,
    stringsAsFactors = FALSE
  )
}

# ---------------------------------------------------------------------------
# Dataset 2: survey-auxiliary case with auxiliary variances AND
# out-of-sample domains (Fay-Herriot with measurement error).
#
# Theme: district-level average herd size (tropical livestock units per
# household) from a livestock survey (direct_est/direct_var), with average
# cropland allocated to fodder (ha) as the auxiliary -- itself an estimate
# from a large, separate agricultural sample survey, so it carries its own
# sampling variance (fodder_area_ha_var) and the measurement-error model
# applies (CLAUDE.md section A5.2). The livestock survey did not cover every
# district the larger agricultural survey covers -- a standard SAE
# situation (CLAUDE.md section A4) -- so some districts are genuinely
# out-of-sample: direct_est is missing, but the auxiliary (and its
# variance) is present, and the app predicts them synthetically.
# ---------------------------------------------------------------------------
generate_survey_livestock_me <- function() {
  # seed/sd/variance-scale combination empirically tuned (not guessed) so
  # that this dataset actually converges under fit_fh_me(), passes both
  # diagnostics, and produces synthetic predictions for its out-of-sample
  # domains when run through the real pipeline -- see
  # tests/testthat/test-example-datasets.R, which re-verifies this on
  # every run rather than trusting this comment.
  set.seed(202)
  m <- 50
  domain_id <- district_names[seq_len(m)]
  n_domain <- sample(25:70, m, replace = TRUE)

  fodder_area_true <- round(stats::rlnorm(m, meanlog = log(8), sdlog = 0.45), 2)
  fodder_area_var <- round((fodder_area_true * 0.18)^2 * stats::runif(m, 0.7, 1.3), 3)
  fodder_area_ha <- round(fodder_area_true + stats::rnorm(m, 0, sqrt(fodder_area_var)), 2)

  true_herd_size <- 3.2 + 0.9 * fodder_area_true
  u <- stats::rnorm(m, 0, 1.1)
  direct_var <- round((50 / n_domain) * stats::runif(m, 0.8, 1.2), 4)
  e <- stats::rnorm(m, 0, sqrt(direct_var))
  direct_est <- round(true_herd_size + u + e, 2)

  # 12 of the 50 districts are out-of-sample for the livestock survey: the
  # agricultural survey (and therefore the auxiliary) still covers them.
  out_of_sample_idx <- c(4, 9, 14, 18, 23, 27, 31, 36, 40, 44, 47, 49)
  direct_est[out_of_sample_idx] <- NA
  direct_var[out_of_sample_idx] <- NA

  data.frame(
    domain_id = domain_id, direct_est = direct_est, direct_var = direct_var,
    n_domain = n_domain, fodder_area_ha = fodder_area_ha, fodder_area_ha_var = fodder_area_var,
    stringsAsFactors = FALSE
  )
}

# ---------------------------------------------------------------------------
# Dataset 3: deliberately problematic case (bias diagnostic fails and/or
# the efficiency gain is negligible).
#
# Theme: district-level average farm-gate maize price (direct_est/
# direct_var, driven by local market conditions with real, substantial
# between-district variation), paired with an auxiliary -- number of
# registered agricultural extension staff per district -- that has no real
# relationship to price at all. A trainee who force-includes a
# plausible-sounding but irrelevant auxiliary is exactly the mistake this
# dataset exists to make visible: CLAUDE.md section A7's verdict must lead
# with the failure, not bury it under a normal-looking report.
# ---------------------------------------------------------------------------
generate_problematic_no_signal <- function() {
  set.seed(303)
  m <- 40
  domain_id <- district_names[seq_len(m)]
  n_domain <- sample(15:50, m, replace = TRUE)

  extension_staff <- sample(4:30, m, replace = TRUE) # unrelated to price by construction

  true_price <- 340
  u <- stats::rnorm(m, 0, 95) # large, genuine between-district variation with no auxiliary to explain it
  direct_var <- round((6200 / n_domain) * stats::runif(m, 0.8, 1.2), 2)
  e <- stats::rnorm(m, 0, sqrt(direct_var))
  direct_est <- round(true_price + u + e, 1)

  data.frame(
    domain_id = domain_id, direct_est = direct_est, direct_var = direct_var,
    n_domain = n_domain, extension_staff = extension_staff,
    stringsAsFactors = FALSE
  )
}

write_csv <- function(df, name) {
  path <- file.path(out_dir, name)
  utils::write.csv(df, path, row.names = FALSE, na = "")
  cat(sprintf("Wrote %s (%d rows)\n", path, nrow(df)))
}

write_csv(generate_census_cereal_yield(), "example_census_cereal_yield.csv")
write_csv(generate_survey_livestock_me(), "example_survey_livestock_me.csv")
write_csv(generate_problematic_no_signal(), "example_problematic_no_signal.csv")
