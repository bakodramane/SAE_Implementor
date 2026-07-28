# End-to-end auxiliary-selection tests, against a freshly started AppDriver
# process per CLAUDE.md section A11 (never a long-lived dev server -- see
# the Phase 1 usei18n() evaluation-order bug that was invisible against one).
# Also covers the module's genuine idle state before any file is uploaded
# and before selection has been run, per the Phase 2 lesson: a state no
# test ever visits (mod_upload's silent req()) is a state that is not
# actually tested, even if every other test passes.

library(shinytest2)

fixture <- function(name) normalizePath(testthat::test_path("..", "testthat", "fixtures", name), mustWork = TRUE)

test_that("auxiliary selection panel shows its genuine idle state before any file is uploaded", {
  app <- AppDriver$new(app_dir = testthat::test_path("..", ".."), name = "selection-idle", height = 1100, width = 1300)
  on.exit(app$stop())

  app$click(selector = "a[data-value='selection']")
  app$wait_for_idle()

  controls_text <- app$get_text("#selection-controls")
  expect_true(grepl("Complete intake and validation", controls_text, fixed = TRUE))
  expect_false(grepl("Run selection", controls_text, fixed = TRUE))

  # output$results does not gate on ready() -- it only checks whether a
  # selection has been run -- so this must already read the idle message
  # even before any file exists, exactly the state a test suite that
  # always uploads a file first would never visit (the Phase 2 lesson).
  expect_true(grepl("No selection has been run yet", app$get_text("#selection-results"), fixed = TRUE))
})

test_that("standard mode: run selection, inspect the path, and feed the chosen subset into estimation", {
  app <- AppDriver$new(app_dir = testthat::test_path("..", ".."), name = "selection-standard", height = 1100, width = 1300)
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

  app$click(selector = "a[data-value='selection']")
  app$wait_for_idle()

  # Idle state again, this time with valid data present but no run yet:
  # the run controls must render, and no result panel should claim a run
  # already happened.
  expect_true(grepl("Run selection", app$get_text("#selection-controls"), fixed = TRUE))
  expect_true(grepl("No selection has been run yet", app$get_text("#selection-results"), fixed = TRUE))

  app$click(selector = "#selection-run")
  app$wait_for_idle(timeout = 15000)

  results_text <- app$get_text("#selection-results")
  expect_true(grepl("Selected auxiliaries|intercept only", results_text))

  path_text <- app$get_text("#selection-path_table")
  expect_true(grepl("cash", path_text, fixed = TRUE) || grepl("mtmed", path_text, fixed = TRUE))

  app$click(selector = "a[data-value='estimate']")
  app$wait_for_idle()
  expect_true(grepl("Estimation will use auxiliaries|Estimation will run an intercept-only", app$get_text("#estimate-controls")))
})

test_that("survey mode: selection surfaces the signal-to-noise table and the cross-mode contrast panel", {
  app <- AppDriver$new(app_dir = testthat::test_path("..", ".."), name = "selection-me", height = 1100, width = 1300)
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

  app$click(selector = "a[data-value='selection']")
  app$wait_for_idle()
  app$click(selector = "#selection-run")
  app$wait_for_idle(timeout = 15000)

  snr_text <- app$get_text("#selection-snr_table")
  expect_true(grepl("cash", snr_text, fixed = TRUE))

  contrast_text <- app$get_text("#selection-contrast_panel")
  expect_true(nzchar(trimws(contrast_text)))
})
