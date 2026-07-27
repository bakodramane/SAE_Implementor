# Structural smoke tests for the module scaffolding: every module's UI
# function must build without error and return renderable UI. Server-level
# smoke tests below cover only the modules that remain Phase 1 stubs
# (selection, estimate, diagnostics, dashboard, report); mod_upload,
# mod_mapping, mod_method, and mod_validate now have real reactive
# behaviour and are tested in test-intake-modules.R instead, where their
# actual (id, i18n, ...) signatures can be exercised properly.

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

stub_server_modules <- c("selection", "estimate", "diagnostics", "dashboard")

test_that("still-stub nav modules' server functions run without error", {
  for (mod in stub_server_modules) {
    server_fn <- get(paste0("mod_", mod, "_server"))
    expect_no_error(shiny::testServer(server_fn, {}))
  }
})

test_that("mod_report_server runs without error", {
  expect_no_error(shiny::testServer(mod_report_server, {}))
})
