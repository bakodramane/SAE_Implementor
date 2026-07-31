# End-to-end spatial-input tests, each against a freshly started AppDriver
# process (CLAUDE.md section A11: fresh-process discipline). Covers Phase
# S1's minimum: the genuine idle state before intake is complete (the exact
# failure mode the Phase 2 shiny::req() bug taught this project to test
# explicitly -- see docs/DEVELOPMENT.md), and the coordinates-upload flow
# reaching a built, row-standardised spatial weights matrix with its
# low-quality-coordinate warning surfaced.

library(shinytest2)

fixture <- function(name) normalizePath(testthat::test_path("..", "testthat", "fixtures", name), mustWork = TRUE)

test_that("the Spatial input tab shows the incomplete-intake message, not a blank panel, before any file is chosen", {
  app <- AppDriver$new(app_dir = testthat::test_path("..", ".."), name = "idle-spatial", height = 1000, width = 1300)
  on.exit(app$stop())

  app$click(selector = "a[data-value='spatial']")
  app$wait_for_idle()

  body <- app$get_text("#spatial-body")
  expect_true(grepl("Complete intake and validation", body, fixed = TRUE))
})

test_that("uploading domain coordinates builds a row-standardised W and surfaces the low-quality warning", {
  app <- AppDriver$new(app_dir = testthat::test_path("..", ".."), name = "spatial-coordinates-flow", height = 1000, width = 1300)
  on.exit(app$stop())

  # Complete intake first (Phase 2 pipeline) -- mirrors test-intake-flow.R.
  app$upload_file(`upload-file` = fixture("clean_census.csv"))
  app$wait_for_idle()
  app$click(selector = "a[data-value='mapping']")
  app$wait_for_idle()
  app$set_inputs(`mapping-domain_id` = "domain_id")
  app$set_inputs(`mapping-direct_est` = "direct_est")
  app$set_inputs(`mapping-direct_var` = "direct_var")
  app$wait_for_idle()

  app$click(selector = "a[data-value='spatial']")
  app$wait_for_idle()

  body <- app$get_text("#spatial-body")
  expect_false(grepl("Complete intake and validation", body, fixed = TRUE))

  app$upload_file(`spatial-coord_file` = fixture("spatial_coords_25.csv"))
  app$wait_for_idle()
  app$set_inputs(`spatial-coord_domain_id` = "domain_id")
  app$set_inputs(`spatial-coord_longitude` = "longitude")
  app$set_inputs(`spatial-coord_latitude` = "latitude")
  app$set_inputs(`spatial-coord_quality` = "quality_flag")
  app$wait_for_idle()

  feedback <- app$get_text("#spatial-feedback")
  expect_true(grepl("Spatial weights matrix built", feedback, fixed = TRUE))
  expect_true(grepl("25 domain", feedback, fixed = TRUE))
  expect_true(grepl("lower-quality", feedback, fixed = TRUE))
  expect_false(grepl("error(s) found", feedback, fixed = TRUE))
})
