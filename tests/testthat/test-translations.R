# Validates inst/i18n/translations.json, the single source of truth for
# every UI string (CLAUDE.md section A9). A break here means the language
# toggle will silently show wrong or missing text somewhere in the app.

translations_path <- testthat::test_path("..", "..", "inst", "i18n", "translations.json")

test_that("translations.json exists and is valid JSON", {
  expect_true(file.exists(translations_path))
  expect_no_error(jsonlite::fromJSON(translations_path))
})

data <- jsonlite::fromJSON(translations_path)

test_that("both required languages are declared", {
  expect_true(all(c("en", "fr") %in% data$languages))
})

test_that("every translation entry has non-empty en and fr text", {
  tr <- data$translation
  expect_true(all(nzchar(trimws(tr$en))))
  expect_true(all(nzchar(trimws(tr$fr))))
})

test_that("no translation key is duplicated", {
  # shiny.i18n uses the "en" column as the lookup key (row name). Verified
  # directly during Phase 5 development (not merely inferred from the
  # column-to-rowname conversion): a duplicate does not silently shadow an
  # earlier entry -- it makes shiny.i18n::Translator$new() throw
  # "duplicate 'row.names' are not allowed" and fail outright, which is at
  # least loud, but this test catches it long before that constructor
  # call, with a message that actually names the problem.
  expect_equal(anyDuplicated(data$translation$en), 0L)
})

test_that("translation values contain no HTML-special characters", {
  # shiny.i18n's usei18n() embeds the translation table into a <script>
  # tag via a plain (non-HTML-marked) string. htmltools escapes '&', '<',
  # '>' when building that tag, but <script> content is not HTML-entity-
  # decoded by the browser, so the escaped value written into the JS
  # object no longer matches the (correctly decoded) data-key attribute
  # on the DOM element -- the translation silently fails to apply. Avoid
  # these characters in translation text entirely; use words instead
  # (e.g. "and" instead of "&"). Discovered and reproduced during Phase 1
  # (see docs/DEVELOPMENT.md).
  offending <- grepl("[&<>]", c(data$translation$en, data$translation$fr))
  expect_false(any(offending))
})
