# Minimal test coverage for the tools/ CI guardrail scripts themselves
# (CLAUDE.md section A11). These are plain Rscript-style scripts, not
# sourceable functions -- each ends with quit(status = ...), so they must
# be run as a genuine subprocess, never source()'d into this test process
# (that would terminate the whole testthat run). Until now they were only
# ever verified by hand (run, inspect output, revert); this file makes
# that a standing regression check, per the Phase 4 maintainer note: "the
# tools/ directory now carries four load-bearing guardrail scripts... a
# natural moment to give them their own minimal test coverage."

app_root <- normalizePath(testthat::test_path("..", ".."))
rscript_bin <- file.path(R.home("bin"), "Rscript")

run_tool <- function(script_relpath, wd = app_root) {
  old_wd <- getwd()
  on.exit(setwd(old_wd), add = TRUE)
  setwd(wd)
  # A non-zero exit is the expected, asserted-on outcome for the "bad"
  # fixture half of every test below; system2() itself only *warns* about
  # it (it does not stop()), so that warning is suppressed here rather
  # than left to pollute this test's own warning count.
  out <- suppressWarnings(system2(
    rscript_bin, args = shQuote(file.path(app_root, "tools", script_relpath)),
    stdout = TRUE, stderr = TRUE
  ))
  list(status = attr(out, "status") %||% 0L, output = paste(out, collapse = "\n"))
}

`%||%` <- function(a, b) if (is.null(a)) b else a

# ---- Every guardrail passes cleanly against the real, current repo --------

test_that("check_hardcoded_strings.R passes against the current repo", {
  res <- run_tool("check_hardcoded_strings.R")
  expect_equal(res$status, 0, info = res$output)
})

test_that("check_translation_coverage.R passes against the current repo", {
  res <- run_tool("check_translation_coverage.R")
  expect_equal(res$status, 0, info = res$output)
})

test_that("check_declared_dependencies.R passes against the current repo", {
  res <- run_tool("check_declared_dependencies.R")
  expect_equal(res$status, 0, info = res$output)
})

test_that("ci_dependencies.R declares the packages the application actually needs", {
  env <- new.env()
  sys.source(file.path(app_root, "tools", "ci_dependencies.R"), envir = env)
  expect_true(is.character(env$ci_declared_packages))
  expect_true(all(c("shiny", "bslib", "shiny.i18n", "emdi", "testthat", "shinytest2") %in% env$ci_declared_packages))
})

# ---- Each checker genuinely fails on a planted violation, in an isolated --
# ---- fixture directory (never the real repo), and passes once removed ----

test_that("check_hardcoded_strings.R fails on a bare UI string and passes once it is wrapped in i18n$t()", {
  fixture_dir <- tempfile("sae-tools-fixture-")
  dir.create(fixture_dir)
  on.exit(unlink(fixture_dir, recursive = TRUE), add = TRUE)
  dir.create(file.path(fixture_dir, "R"))

  writeLines('shiny::h1("A bare hard-coded title")', file.path(fixture_dir, "app.R"))
  bad <- run_tool("check_hardcoded_strings.R", wd = fixture_dir)
  expect_equal(bad$status, 1)
  expect_true(grepl("FAILED", bad$output, fixed = TRUE))

  writeLines('shiny::h1(i18n$t("A translated title"))', file.path(fixture_dir, "app.R"))
  good <- run_tool("check_hardcoded_strings.R", wd = fixture_dir)
  expect_equal(good$status, 0, info = good$output)
})

test_that("check_translation_coverage.R fails on a key missing from translations.json and passes once added", {
  fixture_dir <- tempfile("sae-tools-fixture-")
  dir.create(fixture_dir)
  on.exit(unlink(fixture_dir, recursive = TRUE), add = TRUE)
  dir.create(file.path(fixture_dir, "R"))
  dir.create(file.path(fixture_dir, "inst", "i18n"), recursive = TRUE)

  writeLines('i18n$t("A key nobody translated")', file.path(fixture_dir, "app.R"))
  writeLines(
    '{"languages": ["en", "fr"], "translation": [{"en": "Something else", "fr": "Autre chose"}]}',
    file.path(fixture_dir, "inst", "i18n", "translations.json")
  )
  bad <- run_tool("check_translation_coverage.R", wd = fixture_dir)
  expect_equal(bad$status, 1)
  expect_true(grepl("FAILED", bad$output, fixed = TRUE))

  writeLines(
    '{"languages": ["en", "fr"], "translation": [{"en": "A key nobody translated", "fr": "Une cle que personne n a traduite"}]}',
    file.path(fixture_dir, "inst", "i18n", "translations.json")
  )
  good <- run_tool("check_translation_coverage.R", wd = fixture_dir)
  expect_equal(good$status, 0, info = good$output)
})

test_that("check_declared_dependencies.R fails on an undeclared package and passes once declared", {
  fixture_dir <- tempfile("sae-tools-fixture-")
  dir.create(fixture_dir)
  on.exit(unlink(fixture_dir, recursive = TRUE), add = TRUE)
  dir.create(file.path(fixture_dir, "R"))
  dir.create(file.path(fixture_dir, "tools"))

  writeLines('ci_declared_packages <- c("shiny")', file.path(fixture_dir, "tools", "ci_dependencies.R"))
  writeLines("undeclaredpkg::some_fn()", file.path(fixture_dir, "app.R"))
  bad <- run_tool("check_declared_dependencies.R", wd = fixture_dir)
  expect_equal(bad$status, 1)
  expect_true(grepl("FAILED", bad$output, fixed = TRUE))
  expect_true(grepl("undeclaredpkg", bad$output, fixed = TRUE))

  writeLines('ci_declared_packages <- c("shiny", "undeclaredpkg")', file.path(fixture_dir, "tools", "ci_dependencies.R"))
  good <- run_tool("check_declared_dependencies.R", wd = fixture_dir)
  expect_equal(good$status, 0, info = good$output)
})
