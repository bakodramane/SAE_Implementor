# End-to-end diagnostics/report tests, against a freshly started AppDriver
# process per CLAUDE.md section A11. Covers the genuine idle state (before
# estimation has run -- the Phase 2 lesson: a state no test ever visits is
# a state that isn't actually tested) and the full upload-through-to-
# generated-report flow in both estimation modes. File-download content
# itself is not asserted here (shinytest2/headless Chrome download
# handling is unreliable to script directly); R/fct_report.R's own
# test-report.R already covers build_report()'s content and structure in
# detail, including THE KEY TEST. This file's job is proving the flow is
# wired end to end in a real browser: the button exists, clicking it
# produces the "generated" state, and the download controls appear.

library(shinytest2)

fixture <- function(name) normalizePath(testthat::test_path("..", "testthat", "fixtures", name), mustWork = TRUE)

test_that("diagnostics and report panels show their genuine idle state before estimation has run", {
  app <- AppDriver$new(app_dir = testthat::test_path("..", ".."), name = "report-idle", height = 1100, width = 1300)
  on.exit(app$stop())

  app$click(selector = "a[data-value='diagnostics']")
  app$wait_for_idle()

  expect_true(grepl("Complete estimation before viewing diagnostics", app$get_text("#diagnostics-summary"), fixed = TRUE))
  expect_true(grepl("Complete estimation before generating a report", app$get_text("#diagnostics-report-controls"), fixed = TRUE))
})

test_that("standard FH: upload through to a generated report shows the verdict and download controls", {
  app <- AppDriver$new(app_dir = testthat::test_path("..", ".."), name = "report-standard", height = 1200, width = 1300)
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

  app$click(selector = "a[data-value='estimate']")
  app$wait_for_idle()
  app$click(selector = "#estimate-run")
  app$wait_for_idle(timeout = 15000)

  app$click(selector = "a[data-value='diagnostics']")
  app$wait_for_idle()

  summary_text <- app$get_text("#diagnostics-summary")
  expect_true(grepl("Model quality", summary_text, fixed = TRUE))
  expect_false(grepl("Complete estimation", summary_text, fixed = TRUE))

  expect_true(grepl("Generate report", app$get_text("#diagnostics-report-controls"), fixed = TRUE))
  expect_true(grepl("No report has been generated yet", app$get_text("#diagnostics-report-downloads"), fixed = TRUE))

  app$click(selector = "#diagnostics-report-generate")
  app$wait_for_idle(timeout = 15000)

  downloads_text <- app$get_text("#diagnostics-report-downloads")
  expect_true(grepl("Report generated", downloads_text, fixed = TRUE))
  expect_true(grepl("Download report", downloads_text, fixed = TRUE))
  expect_true(grepl("Download settings", downloads_text, fixed = TRUE))
})

test_that("FH-ME: upload through to a generated report works in survey mode", {
  app <- AppDriver$new(app_dir = testthat::test_path("..", ".."), name = "report-me", height = 1200, width = 1300)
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

  app$click(selector = "a[data-value='estimate']")
  app$wait_for_idle()
  app$click(selector = "#estimate-run")
  app$wait_for_idle(timeout = 15000)

  app$click(selector = "a[data-value='diagnostics']")
  app$wait_for_idle()
  expect_true(grepl("Model quality", app$get_text("#diagnostics-summary"), fixed = TRUE))

  app$click(selector = "#diagnostics-report-generate")
  app$wait_for_idle(timeout = 15000)

  downloads_text <- app$get_text("#diagnostics-report-downloads")
  expect_true(grepl("Report generated", downloads_text, fixed = TRUE))
})
