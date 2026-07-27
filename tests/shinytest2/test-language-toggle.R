# End-to-end test: the language toggle mid-session, per CLAUDE.md section
# A11 ("End-to-end tests (shinytest2) covering at minimum: ... the language
# toggle mid-session"). Drives a real headless browser against the running
# app -- the only way to prove the client-side translation swap (see
# docs/DEVELOPMENT.md) actually reaches the DOM, and that switching
# languages does not reset application state (here: the active nav tab).

library(shinytest2)

test_that("language toggle switches UI text and preserves navigation state", {
  app <- AppDriver$new(
    app_dir = testthat::test_path("..", ".."),
    name = "language-toggle",
    height = 800, width = 1200
  )
  on.exit(app$stop())

  # Starts in English on the first (Upload) tab.
  nav_text_en <- app$get_text("#main_nav")
  for (label in c("Upload", "Column mapping", "Method", "Auxiliary selection", "Estimation", "Diagnostics and report", "Dashboard")) {
    expect_true(grepl(label, nav_text_en, fixed = TRUE), info = label)
  }

  # Move to a non-default tab before switching language, so we can prove
  # the switch does not reset navigation state.
  app$click(selector = "a[data-value='diagnostics']")
  expect_equal(app$get_value(input = "main_nav"), "diagnostics")

  app$set_inputs(selected_language = "fr")
  app$wait_for_idle()

  # Nav labels and the active view's placeholder text switched to French.
  expect_equal(app$get_value(input = "main_nav"), "diagnostics")
  nav_text <- app$get_text("#main_nav")
  expect_true(grepl("Diagnostics et rapport", nav_text, fixed = TRUE))
  expect_true(grepl("Correspondance des colonnes", nav_text, fixed = TRUE))

  body_text <- app$get_text("body")
  expect_true(grepl("Ce module calculera l'ensemble complet des diagnostics", body_text, fixed = TRUE))
  expect_false(grepl("This module will compute the full diagnostic suite", body_text, fixed = TRUE))

  # Switching back to English restores the English text, still on the same tab.
  app$set_inputs(selected_language = "en")
  app$wait_for_idle()
  expect_equal(app$get_value(input = "main_nav"), "diagnostics")
  expect_true(grepl("Diagnostics and report", app$get_text("#main_nav"), fixed = TRUE))
})
