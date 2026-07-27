# End-to-end intake tests, each against a freshly started AppDriver process
# (CLAUDE.md section A11: a long-lived dev server can mask per-session
# state bugs -- see docs/DEVELOPMENT.md for the Phase 1 case that motivated
# this rule). Covers the two scenarios CLAUDE.md Part B Phase 2 requires at
# minimum: a valid file reaching a clean validated state, and a malformed
# file producing the correct translated message and blocking progression.

library(shinytest2)

fixture <- function(name) normalizePath(testthat::test_path("..", "testthat", "fixtures", name), mustWork = TRUE)

test_that("the Method tab shows the upload-prompt message, not a blank panel, before any file is chosen", {
  # Regression test: mod_upload_server's parsed() previously used
  # shiny::req(input$file), a SILENT stop that propagated through
  # mod_validate's ready() check and left #validate-feedback permanently
  # empty. Caught only by looking at a genuinely fresh, untouched app --
  # exactly the process-freshness failure mode CLAUDE.md section A11
  # warns about. See docs/DEVELOPMENT.md.
  app <- AppDriver$new(app_dir = testthat::test_path("..", ".."), name = "idle-intake", height = 1000, width = 1300)
  on.exit(app$stop())

  app$click(selector = "a[data-value='method']")
  app$wait_for_idle()

  feedback <- app$get_text("#validate-feedback")
  expect_true(grepl("Upload a CSV file", feedback, fixed = TRUE))
})

test_that("a valid census CSV, once mapped, reaches a clean validated state", {
  app <- AppDriver$new(app_dir = testthat::test_path("..", ".."), name = "valid-intake", height = 1000, width = 1300)
  on.exit(app$stop())

  app$upload_file(`upload-file` = fixture("clean_census.csv"))
  app$wait_for_idle()

  status <- app$get_text("#upload-status")
  expect_true(grepl("Parsed 25 row", status, fixed = TRUE))
  expect_true(grepl("Detected delimiter", status, fixed = TRUE))

  app$click(selector = "a[data-value='mapping']")
  app$wait_for_idle()
  app$set_inputs(`mapping-domain_id` = "domain_id")
  app$set_inputs(`mapping-direct_est` = "direct_est")
  app$set_inputs(`mapping-direct_var` = "direct_var")
  app$set_inputs(`mapping-auxiliaries` = c("cash", "mtmed"))
  app$wait_for_idle()

  app$click(selector = "a[data-value='method']")
  app$wait_for_idle()

  feedback <- app$get_text("#validate-feedback")
  expect_true(grepl("Validated", feedback, fixed = TRUE))
  expect_true(grepl("25 in-sample", feedback, fixed = TRUE))
  expect_true(grepl("0 out-of-sample", feedback, fixed = TRUE))
  expect_false(grepl("error", feedback, ignore.case = TRUE))
})

test_that("a malformed (ambiguous-delimiter) file shows the translated error and blocks progression", {
  app <- AppDriver$new(app_dir = testthat::test_path("..", ".."), name = "malformed-intake", height = 1000, width = 1300)
  on.exit(app$stop())

  app$upload_file(`upload-file` = fixture("ambiguous_delimiter.csv"))
  app$wait_for_idle()

  status <- app$get_text("#upload-status")
  expect_true(grepl("could not confidently determine the column delimiter", status, fixed = TRUE))

  app$click(selector = "a[data-value='method']")
  app$wait_for_idle()

  feedback <- app$get_text("#validate-feedback")
  expect_true(grepl("Fix the upload error above before continuing", feedback, fixed = TRUE))
  expect_false(grepl("Validated", feedback, fixed = TRUE))
})

test_that("the language toggle translates upload and validation feedback mid-session, on a fresh process", {
  app <- AppDriver$new(app_dir = testthat::test_path("..", ".."), name = "intake-language-toggle", height = 1000, width = 1300)
  on.exit(app$stop())

  app$upload_file(`upload-file` = fixture("clean_census.csv"))
  app$wait_for_idle()
  app$click(selector = "a[data-value='mapping']")
  app$wait_for_idle()
  app$set_inputs(`mapping-domain_id` = "domain_id")
  app$set_inputs(`mapping-direct_est` = "direct_est")
  app$set_inputs(`mapping-direct_var` = "direct_var")
  app$wait_for_idle()
  app$click(selector = "a[data-value='method']")
  app$wait_for_idle()

  expect_true(grepl("Validated", app$get_text("#validate-feedback"), fixed = TRUE))

  app$set_inputs(selected_language = "fr")
  app$wait_for_idle()

  feedback_fr <- app$get_text("#validate-feedback")
  expect_true(grepl("Validé", feedback_fr, fixed = TRUE))
  expect_false(grepl("Validated", feedback_fr, fixed = TRUE))
})
