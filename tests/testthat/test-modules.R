# Structural smoke tests for the Phase 1 module scaffolding: every module's
# UI function must build without error and return renderable UI, and every
# module's server function must run without error inside a moduleServer
# context. This does not test behaviour (there is none yet) -- it proves the
# scaffolding is wired correctly, matching the Phase 1 acceptance criterion
# that every navigation target renders.

i18n <- shiny.i18n::Translator$new(
  translation_json_path = testthat::test_path("..", "..", "inst", "i18n", "translations.json")
)
i18n$set_translation_language("en")

nav_modules <- c(
  "upload", "mapping", "method", "selection", "estimate", "diagnostics", "dashboard"
)

test_that("every nav module's UI function returns renderable UI", {
  for (mod in nav_modules) {
    ui_fn <- get(paste0("mod_", mod, "_ui"))
    result <- ui_fn(mod, i18n)
    expect_true(
      inherits(result, "shiny.tag") || inherits(result, "shiny.tag.list"),
      info = paste("mod_", mod, "_ui did not return a UI element")
    )
  }
})

test_that("mod_validate_ui and mod_report_ui return renderable UI", {
  expect_true(inherits(mod_validate_ui("validate", i18n), c("shiny.tag", "shiny.tag.list")))
  expect_true(inherits(mod_report_ui("report", i18n), c("shiny.tag", "shiny.tag.list")))
})

test_that("every nav module's server function runs without error", {
  for (mod in nav_modules) {
    server_fn <- get(paste0("mod_", mod, "_server"))
    expect_no_error(shiny::testServer(server_fn, {}))
  }
})

test_that("mod_validate_server and mod_report_server run without error", {
  expect_no_error(shiny::testServer(mod_validate_server, {}))
  expect_no_error(shiny::testServer(mod_report_server, {}))
})
