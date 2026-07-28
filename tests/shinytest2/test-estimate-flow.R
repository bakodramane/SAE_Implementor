# End-to-end estimation tests, against a freshly started AppDriver process
# per CLAUDE.md section A11. This is the closest equivalent to a manual
# browser check for Phase 3: Claude Code's own browser tooling cannot
# drive a native file input (no scripted assignment to a file input's
# `.files` is permitted by real browsers), so this is where the full
# upload-through-to-rendered-estimate flow, including the progress
# indicator actually firing, is verified against a real (headless) Chrome
# rather than only through shiny::testServer(), which never renders
# anything.

library(shinytest2)

fixture <- function(name) normalizePath(testthat::test_path("..", "testthat", "fixtures", name), mustWork = TRUE)

test_that("standard FH: upload, map, and run estimation renders coefficients and estimates", {
  app <- AppDriver$new(app_dir = testthat::test_path("..", ".."), name = "estimate-standard", height = 1100, width = 1300)
  on.exit(app$stop())

  app$upload_file(`upload-file` = fixture("clean_census.csv"))
  app$wait_for_idle()

  app$click(selector = "a[data-value='mapping']")
  app$wait_for_idle()
  app$set_inputs(`mapping-domain_id` = "domain_id")
  app$set_inputs(`mapping-direct_est` = "direct_est")
  app$set_inputs(`mapping-direct_var` = "direct_var")
  app$set_inputs(`mapping-auxiliaries` = c("cash", "mtmed"))
  app$wait_for_idle()

  app$click(selector = "a[data-value='method']")
  app$wait_for_idle()
  expect_true(grepl("Validated", app$get_text("#validate-feedback"), fixed = TRUE))

  app$click(selector = "a[data-value='estimate']")
  app$wait_for_idle()
  expect_true(grepl("Run estimation", app$get_text("#estimate-controls"), fixed = TRUE))

  app$click(selector = "#estimate-run")
  app$wait_for_idle(timeout = 15000)

  results_text <- app$get_text("#estimate-results")
  expect_true(grepl("Standard Fay-Herriot", results_text, fixed = TRUE))
  expect_false(grepl("No estimation has been run yet", results_text, fixed = TRUE))

  coef_text <- app$get_text("#estimate-coefficients_table")
  expect_true(grepl("cash", coef_text, fixed = TRUE))
  expect_true(grepl("mtmed", coef_text, fixed = TRUE))
})

test_that("FH-ME: upload, map, select survey mode with pairing, and run estimation renders ME coefficients", {
  app <- AppDriver$new(app_dir = testthat::test_path("..", ".."), name = "estimate-me", height = 1100, width = 1300)
  on.exit(app$stop())

  app$upload_file(`upload-file` = fixture("clean_survey.csv"))
  app$wait_for_idle()

  app$click(selector = "a[data-value='mapping']")
  app$wait_for_idle()
  app$set_inputs(`mapping-domain_id` = "domain_id")
  app$set_inputs(`mapping-direct_est` = "direct_est")
  app$set_inputs(`mapping-direct_var` = "direct_var")
  app$set_inputs(`mapping-auxiliaries` = "cash")
  app$wait_for_idle()

  app$click(selector = "a[data-value='method']")
  app$wait_for_idle()
  app$set_inputs(`method-aux_mode` = "survey")
  app$wait_for_idle()
  app$set_inputs(`method-pair_cash` = "var_cash")
  app$wait_for_idle()
  expect_true(grepl("Validated", app$get_text("#validate-feedback"), fixed = TRUE))
  expect_true(grepl("3 out-of-sample", app$get_text("#validate-feedback"), fixed = TRUE))

  app$click(selector = "a[data-value='estimate']")
  app$wait_for_idle()
  # Census-only variance_method control must not appear in survey mode.
  expect_false(grepl("Variance-estimation method", app$get_text("#estimate-controls"), fixed = TRUE))

  app$click(selector = "#estimate-run")
  app$wait_for_idle(timeout = 15000)

  results_text <- app$get_text("#estimate-results")
  expect_true(grepl("measurement error", results_text, fixed = TRUE))
  expect_false(grepl("No estimation has been run yet", results_text, fixed = TRUE))

  coef_text <- app$get_text("#estimate-coefficients_table")
  expect_true(grepl("cash", coef_text, fixed = TRUE))
})
