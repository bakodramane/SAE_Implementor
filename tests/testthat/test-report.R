# Correctness tests for R/fct_report.R (CLAUDE.md section A7, "Non-negotiable").
#
# THE KEY TEST in this file is
# "build_report places the verdict as the first section, by position, for
# a failing model" below. It asserts on WHERE the verdict section sits
# among every other section's position in the rendered HTML string, not
# merely that the failure text exists somewhere in the document -- a
# warning present but buried on page four is exactly the failure this
# phase exists to prevent, and a test that only checked presence would
# pass that failure mode. A companion test asserts the opposite discipline:
# a passing model must NOT have the verdict first, so the ordering logic
# discriminates rather than always leading with a warning.

i18n <- shiny.i18n::Translator$new(
  translation_json_path = testthat::test_path("..", "..", "inst", "i18n", "translations.json")
)
i18n$set_translation_language("en")

print_css <- paste(readLines(testthat::test_path("..", "..", "inst", "report", "print.css")), collapse = "\n")

mk_validated <- function(d, auxiliaries, domain_id = "domain_id", direct_est = "direct_est",
                         direct_var = "direct_var", n_domain = NA_character_) {
  list(
    data = d,
    roles = list(domain_id = domain_id, direct_est = direct_est, direct_var = direct_var,
                 n_domain = n_domain, auxiliaries = auxiliaries),
    direct_var_input = "variance", direct_var_values = d[[direct_var]],
    aux_mode = "census", aux_variance_map = NULL,
    out_of_sample = is.na(d[[direct_est]]), n_in_sample = sum(!is.na(d[[direct_est]])),
    n_out_of_sample = sum(is.na(d[[direct_est]])),
    errors = list(), warnings = list(), valid = TRUE
  )
}

# Same fixtures as test-diagnostics.R, verified there to pass/fail the
# verdict as intended; reused here so this file tests report STRUCTURE,
# not diagnostic correctness (already covered elsewhere).
mk_good_model_fixture <- function() {
  set.seed(7)
  m <- 60
  domain_id <- sprintf("D%02d", 1:m)
  x <- stats::rnorm(m, 100, 20)
  u <- stats::rnorm(m, 0, 15)
  e <- stats::rnorm(m, 0, 10)
  direct_est <- 10 + 2 * x + u + e
  direct_var <- rep(100, m)
  d <- data.frame(domain_id = domain_id, direct_est = direct_est, direct_var = direct_var, x = x,
                  n_domain = sample(15:60, m, replace = TRUE), stringsAsFactors = FALSE)
  mk_validated(d, "x", n_domain = "n_domain")
}

mk_bad_model_fixture <- function() {
  data("eusilcA_smpAgg", package = "emdi", envir = environment())
  set.seed(99)
  d <- eusilcA_smpAgg
  d$Noise <- stats::rnorm(nrow(d), 0, 1)
  mk_validated(d, "Noise", domain_id = "Domain", direct_est = "Mean", direct_var = "Var_Mean")
}

mk_meta <- function(result) {
  list(
    file_name = "test.csv", file_hash = "deadbeef", row_count = 60,
    mode_label_key = get_estimation_method(result$method)$label_key,
    run_date = "2026-01-01", app_version = "0.0.1"
  )
}

# Every section id build_report() can emit, used to find each one's
# position in the rendered document without depending on which ones a
# particular run actually includes.
all_section_ids <- c(
  "section-verdict", "section-metadata", "section-data-summary", "section-selection-path",
  "section-model-output", "section-model-diagnostics", "section-bias", "section-efficiency",
  "section-shrinkage", "section-quality", "section-warnings"
)

section_positions <- function(html) {
  pos <- vapply(all_section_ids, function(id) {
    m <- regexpr(paste0('id="', id, '"'), html, fixed = TRUE)
    as.integer(m)
  }, integer(1))
  pos[pos > 0] # drop sections this run didn't include
}

# ---- report_section_order(): the ordering decision, tested in isolation --

test_that("report_section_order puts verdict first when the verdict leads with failure", {
  order <- report_section_order(list(leads_with_failure = TRUE))
  expect_equal(order[1], "verdict")
})

test_that("report_section_order puts metadata first, verdict second, when the verdict does not lead with failure", {
  order <- report_section_order(list(leads_with_failure = FALSE))
  expect_equal(order[1], "metadata")
  expect_equal(order[2], "verdict")
})

# ---- THE KEY TEST -----------------------------------------------------------

test_that("build_report places the verdict as the first section, by position, for a failing model", {
  validated <- mk_bad_model_fixture()
  result <- fit_fh_standard(validated)
  stopifnot(isTRUE(result$converged))
  diagnostics <- run_diagnostics(result, validated)
  stopifnot(diagnostics$verdict$leads_with_failure) # confirm the fixture still triggers failure

  html <- build_report(diagnostics, mk_meta(result), i18n, print_css = print_css)
  positions <- section_positions(html)

  # The assertion that matters: verdict's position is the SMALLEST of
  # every section position in the document -- i.e. it is literally the
  # first section rendered, not merely present somewhere in the page.
  expect_equal(names(which.min(positions)), "section-verdict")
  expect_true(positions[["section-verdict"]] < positions[["section-metadata"]])
  expect_true(grepl('class="report-section verdict-fail"', html, fixed = TRUE))
})

test_that("build_report does NOT lead with the verdict for a well-behaved, passing model", {
  validated <- mk_good_model_fixture()
  result <- fit_fh_standard(validated)
  stopifnot(isTRUE(result$converged))
  diagnostics <- run_diagnostics(result, validated)
  stopifnot(!diagnostics$verdict$leads_with_failure) # confirm the fixture still passes

  html <- build_report(diagnostics, mk_meta(result), i18n, print_css = print_css)
  positions <- section_positions(html)

  expect_equal(names(which.min(positions)), "section-metadata")
  expect_true(positions[["section-metadata"]] < positions[["section-verdict"]])
  expect_true(grepl('class="report-section verdict-pass"', html, fixed = TRUE))
  expect_false(grepl('class="report-section verdict-fail"', html, fixed = TRUE))
})

# ---- Self-contained / offline-capable ---------------------------------------

test_that("the rendered report contains no external network references", {
  validated <- mk_good_model_fixture()
  result <- fit_fh_standard(validated)
  diagnostics <- run_diagnostics(result, validated)
  html <- build_report(diagnostics, mk_meta(result), i18n, print_css = print_css)

  # Any src=/href= pointing at an external URL would break offline use
  # (CLAUDE.md section A1, "work offline"). xmlns declarations reference
  # URLs as namespace identifiers, not fetched resources, so this checks
  # actual src=/href= attribute values specifically.
  ext_refs <- regmatches(html, gregexpr('(src|href)\\s*=\\s*"https?://[^"]*"', html))[[1]]
  expect_length(ext_refs, 0)
  expect_true(startsWith(html, "<!DOCTYPE html>"))
})

# ---- Bilingual ---------------------------------------------------------------

test_that("build_report renders in French when the translator is set to French", {
  i18n_fr <- shiny.i18n::Translator$new(
    translation_json_path = testthat::test_path("..", "..", "inst", "i18n", "translations.json")
  )
  i18n_fr$set_translation_language("fr")

  validated <- mk_bad_model_fixture()
  result <- fit_fh_standard(validated)
  diagnostics <- run_diagnostics(result, validated)
  html <- build_report(diagnostics, mk_meta(result), i18n_fr, print_css = print_css)

  expect_true(grepl("Qualité du mod\u00e8le", html))
  expect_true(grepl("Informations sur l'ex\u00e9cution", html))
  expect_false(grepl("Model quality", html, fixed = TRUE))
})

# ---- Selection path section: present only when selection was run -----------

test_that("the selection-path section is omitted when no selection result is supplied", {
  validated <- mk_good_model_fixture()
  result <- fit_fh_standard(validated)
  diagnostics <- run_diagnostics(result, validated)
  html <- build_report(diagnostics, mk_meta(result), i18n, selection = NULL, print_css = print_css)
  expect_false(grepl('id="section-selection-path"', html, fixed = TRUE))
})

test_that("the selection-path section is included and shows the chosen auxiliaries when selection was run", {
  validated <- mk_good_model_fixture()
  selection <- select_auxiliaries_with_contrast(validated, search = "forward")
  stopifnot(isTRUE(selection$primary$converged))
  result <- fit_fh_standard(subset_validated(validated, selection$primary$auxiliaries))
  diagnostics <- run_diagnostics(result, validated)

  html <- build_report(diagnostics, mk_meta(result), i18n, selection = selection, print_css = print_css)
  expect_true(grepl('id="section-selection-path"', html, fixed = TRUE))
  expect_true(grepl(selection$primary$search, html, fixed = TRUE))
})

# ---- Graceful degradation without n_domain ----------------------------------

test_that("the shrinkage plot is omitted, with an explanatory note, when n_domain was not mapped", {
  validated <- mk_good_model_fixture()
  validated$roles$n_domain <- NA_character_
  result <- fit_fh_standard(validated)
  diagnostics <- run_diagnostics(result, validated)
  html <- build_report(diagnostics, mk_meta(result), i18n, print_css = print_css)

  expect_true(grepl("Sample size per domain was not provided", html, fixed = TRUE))
})

# ---- Settings export ---------------------------------------------------------

test_that("build_settings_export round-trips the roles, mode, and estimation choices", {
  validated <- mk_good_model_fixture()
  result <- fit_fh_standard(validated)
  json <- build_settings_export(validated, result)
  parsed <- jsonlite::fromJSON(json)

  expect_equal(parsed$roles$domain_id, "domain_id")
  expect_equal(parsed$roles$auxiliaries, "x")
  expect_equal(parsed$aux_mode, "census")
  expect_equal(parsed$estimation$method, "fh_standard")
  expect_null(parsed$selection)
})

test_that("build_settings_export includes the selection block when selection was run", {
  validated <- mk_good_model_fixture()
  selection <- select_auxiliaries_with_contrast(validated, search = "forward")
  result <- fit_fh_standard(subset_validated(validated, selection$primary$auxiliaries))
  json <- build_settings_export(validated, result, selection)
  parsed <- jsonlite::fromJSON(json)

  expect_equal(parsed$selection$search, "forward")
  expect_equal(parsed$selection$method, "fh_standard")
})

# ---- Plot rendering: readable text, not the corrupted-glyph regression -----

test_that("render_plot_svg produces real <text> elements, not embedded glyph-outline references", {
  svg <- render_plot_svg(function() {
    graphics::plot(1:5, main = "Readable Title", xlab = "Readable Axis")
  })
  # This is the exact regression Phase 5 development hit with
  # grDevices::svg(): the title text must appear as a literal substring
  # (svglite emits real <text> nodes), not be reconstructable only from a
  # <defs> glyph-outline table referenced via <use> elements.
  expect_true(grepl("Readable Title", svg, fixed = TRUE))
  expect_true(grepl("Readable Axis", svg, fixed = TRUE))
})
