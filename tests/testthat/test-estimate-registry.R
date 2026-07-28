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
