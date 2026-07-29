# End-to-end dashboard tests, against a freshly started AppDriver process
# per CLAUDE.md section A11. Correctness of the flagged-domains logic
# itself is proven in tests/testthat/test-dashboard.R (THE KEY TEST); this
# file's job -- matching tests/shinytest2/test-report-flow.R's own stated
# scope for the report -- is proving the dashboard is wired end to end in
# a real browser: the idle state renders before estimation, and the
# flagged-domains panel plus the tabbed views appear after a real
# estimation run, in both standard and ME mode.

library(shinytest2)

fixture <- function(name) normalizePath(testthat::test_path("..", "testthat", "fixtures", name), mustWork = TRUE)

test_that("the dashboard shows its genuine idle state before estimation has run", {
  app <- AppDriver$new(app_dir = testthat::test_path("..", ".."), name = "dashboard-idle", height = 1100, width = 1300)
  on.exit(app$stop())

  app$click(selector = "a[data-value='dashboard']")
  app$wait_for_idle()

  expect_true(grepl("Complete estimation before viewing the dashboard", app$get_text("#dashboard-idle"), fixed = TRUE))
})

test_that("standard FH: after estimation, the dashboard shows the flagged-domains panel and the tabbed views", {
  app <- AppDriver$new(app_dir = testthat::test_path("..", ".."), name = "dashboard-standard", height = 1300, width = 1400)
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

  app$click(selector = "a[data-value='dashboard']")
  app$wait_for_idle(timeout = 15000)

  # get_html() can return more than one matched node's markup; the
  # assertion only needs at least one to carry the alert styling.
  flagged_html <- app$get_html("#dashboard-flagged_panel")
  expect_true(any(grepl("alert", flagged_html, fixed = TRUE)))

  main_text <- app$get_text("#dashboard-panel")
  expect_true(grepl("Estimates table", main_text, fixed = TRUE))
  expect_true(grepl("Direct vs model", main_text, fixed = TRUE))
  expect_true(grepl("CV comparison", main_text, fixed = TRUE))
  expect_true(grepl("Ranking stability", main_text, fixed = TRUE))
  expect_true(grepl("Shrinkage", main_text, fixed = TRUE))
  expect_true(grepl("Residual diagnostics", main_text, fixed = TRUE))
  expect_true(grepl("Map", main_text, fixed = TRUE))

  expect_true(app$get_js(sprintf(
    "document.querySelectorAll('#%s table').length > 0", "dashboard-estimates_table"
  )))
})

test_that("FH-ME: the dashboard renders after estimation in survey mode", {
  app <- AppDriver$new(app_dir = testthat::test_path("..", ".."), name = "dashboard-me", height = 1300, width = 1400)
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

  app$click(selector = "a[data-value='dashboard']")
  app$wait_for_idle(timeout = 15000)

  # get_html() can return more than one matched node's markup; the
  # assertion only needs at least one to carry the alert styling.
  flagged_html <- app$get_html("#dashboard-flagged_panel")
  expect_true(any(grepl("alert", flagged_html, fixed = TRUE)))
})
