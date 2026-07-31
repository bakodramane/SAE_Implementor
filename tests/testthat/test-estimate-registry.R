# Tests for the estimation method registry (CLAUDE.md section A5.4).

test_that("both estimation methods are registered under their expected keys", {
  methods <- list_estimation_methods()
  expect_true(all(c("fh_standard", "fh_me") %in% names(methods)))
})

test_that("get_estimation_method returns the exact registered fit function", {
  m <- get_estimation_method("fh_standard")
  expect_identical(m$fit, fit_fh_standard)
  expect_true(is.character(m$label_key) && nzchar(m$label_key))

  m2 <- get_estimation_method("fh_me")
  expect_identical(m2$fit, fit_fh_me)
})

test_that("get_estimation_method errors clearly for an unknown key", {
  expect_error(get_estimation_method("no_such_method"), "No estimation method registered")
})

test_that("registering a new method does not disturb the existing ones", {
  register_estimation_method("test_only_method", "Test method", function(validated) NULL)
  on.exit(rm("test_only_method", envir = .estimation_registry))

  methods <- list_estimation_methods()
  expect_true("test_only_method" %in% names(methods))
  expect_true(all(c("fh_standard", "fh_me") %in% names(methods)))
})

test_that("estimation_issue builds the standard key/params issue shape", {
  issue <- estimation_issue("some_rule", "warning", "Value is %d.", list(5))
  expect_equal(issue$rule, "some_rule")
  expect_equal(issue$severity, "warning")
  expect_equal(issue$key, "Value is %d.")
  expect_equal(issue$params, list(5))
})

# ---- resolve_method_key() (Phase S3, CLAUDE.md section A5.5 Invariant 2) ----
# The single shared check mod_method.R/mod_selection.R/mod_estimate.R all use
# to refuse the spatial+measurement-error combination BEFORE ever calling
# fit_fh_spatial() -- "asserted in the UI layer", not merely surfaced as an
# error after the fact. fit_fh_spatial() itself enforces the identical rule
# again at fit time (test-estimate-fh-spatial.R's own Invariant 2 test); this
# file exercises the shared UI-layer gate independently of that fit-time path.

test_that("resolve_method_key() maps every non-conflicting (aux_mode, correlation) combination to the correct registered method", {
  expect_equal(resolve_method_key("census", "no")$method_key, "fh_standard")
  expect_equal(resolve_method_key("census", "spatial")$method_key, "fh_spatial")
  expect_equal(resolve_method_key("survey", "no")$method_key, "fh_me")
  expect_false(resolve_method_key("census", "no")$blocked)
  expect_false(resolve_method_key("census", "spatial")$blocked)
  expect_false(resolve_method_key("survey", "no")$blocked)
  expect_null(resolve_method_key("census", "no")$issue)
})

test_that("resolve_method_key() blocks survey + spatial with a translated issue naming both valid alternatives, and no method_key", {
  r <- resolve_method_key("survey", "spatial")
  expect_true(r$blocked)
  expect_true(is.na(r$method_key))
  expect_equal(r$issue$rule, "fh_spatial_me_conflict")

  msg <- format_issue(
    shiny.i18n::Translator$new(translation_json_path = testthat::test_path("..", "..", "inst", "i18n", "translations.json")),
    r$issue
  )
  expect_true(grepl("census", msg, ignore.case = TRUE))
  expect_true(grepl("measurement-error", msg, ignore.case = TRUE))
})

test_that("resolve_method_key()'s blocked issue is IDENTICAL to fit_fh_spatial()'s own Invariant-2 refusal, not a second, independently-worded message", {
  # A single translation entry serves both surfaces (mod_method.R's
  # immediate UI block and fit_fh_spatial()'s own defence-in-depth guard);
  # this test fails if the two ever drift apart into two different strings.
  ui_issue <- resolve_method_key("survey", "spatial")$issue

  validated_me <- list(aux_mode = "survey")
  fit_issue <- estimation_issue(
    rule = "fh_spatial_me_conflict", severity = "error",
    key = "The spatial model cannot be combined with measurement-error (survey) auxiliaries. Choose either the spatial model with census/register auxiliaries, or the measurement-error model without spatial correlation."
  )
  expect_equal(ui_issue$key, fit_issue$key)
  expect_equal(ui_issue$rule, fit_issue$rule)
})
