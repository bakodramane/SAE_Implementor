# Server-level tests for the Phase 2 intake modules (mod_upload, mod_mapping,
# mod_method, mod_validate), each exercised through shiny::testServer() with
# its real (id, i18n, ...) signature. Where possible these go through real
# fixture CSV files parsed by the actual parse_csv(), not hand-built data
# frames already shaped the way downstream code expects -- a rule tested
# only against a convenient in-memory object is not proof the real upload
# pipeline produces that shape correctly.

i18n <- shiny.i18n::Translator$new(
  translation_json_path = testthat::test_path("..", "..", "inst", "i18n", "translations.json")
)
i18n$set_translation_language("en")

fixture <- function(name) testthat::test_path("fixtures", name)

# ---- mod_upload_server ------------------------------------------------------

test_that("mod_upload_server returns NULL (not a silently stalled reactive) before any file is chosen", {
  # Regression test: parsed() previously used shiny::req(input$file), which
  # raises a SILENT stop rather than returning NULL. That silently
  # propagated into every downstream reactive that calls parsed()
  # (mod_validate's "ready" check in particular), leaving the validation
  # feedback panel permanently blank instead of showing the "upload a
  # file" message -- found only by looking at a running app with no file
  # uploaded yet, a state none of the other automated tests exercised.
  shiny::testServer(mod_upload_server, args = list(i18n = i18n), {
    expect_null(parsed())
  })
})

test_that("mod_upload_server parses a real clean file and exposes it reactively", {
  shiny::testServer(mod_upload_server, args = list(i18n = i18n), {
    session$setInputs(file = list(datapath = fixture("clean_census.csv"), name = "clean_census.csv"))
    p <- parsed()
    expect_true(p$ok)
    expect_equal(nrow(p$data), 25)
    expect_equal(p$delimiter, ",")
    expect_equal(p$encoding, "UTF-8")
  })
})

test_that("mod_upload_server surfaces the ambiguous-delimiter error, not a silently mis-parsed table", {
  shiny::testServer(mod_upload_server, args = list(i18n = i18n), {
    session$setInputs(file = list(datapath = fixture("ambiguous_delimiter.csv"), name = "ambiguous_delimiter.csv"))
    p <- parsed()
    expect_false(p$ok)
    expect_null(p$data)
    expect_true(grepl("delimiter", p$key, ignore.case = TRUE))
  })
})

test_that("mod_upload_server handles semicolon, UTF-8 BOM, and Latin-1 fixtures correctly", {
  cases <- list(
    list(file = "semicolon.csv", delimiter = ";", encoding = "UTF-8"),
    list(file = "utf8_bom.csv", delimiter = ",", encoding = "UTF-8"),
    list(file = "latin1.csv", delimiter = ",", encoding = "latin1")
  )
  for (cs in cases) {
    shiny::testServer(mod_upload_server, args = list(i18n = i18n), {
      session$setInputs(file = list(datapath = fixture(cs$file), name = cs$file))
      p <- parsed()
      expect_true(p$ok, info = cs$file)
      expect_equal(p$delimiter, cs$delimiter, info = cs$file)
      expect_equal(p$encoding, cs$encoding, info = cs$file)
    })
  }
})

# ---- mod_mapping_server ------------------------------------------------------

test_that("mod_mapping_server converts blank selections to NA and passes through selections", {
  parsed_stub <- shiny::reactiveVal(parse_csv(fixture("clean_census.csv")))
  shiny::testServer(mod_mapping_server, args = list(i18n = i18n, parsed = parsed_stub), {
    session$setInputs(
      domain_id = "domain_id", direct_est = "direct_est", direct_var = "direct_var",
      direct_var_input = "se", n_domain = "", auxiliaries = c("cash", "mtmed")
    )
    m <- mapping()
    expect_equal(m$domain_id, "domain_id")
    expect_equal(m$direct_est, "direct_est")
    expect_equal(m$direct_var, "direct_var")
    expect_equal(m$direct_var_input, "se")
    expect_true(is.na(m$n_domain))
    expect_equal(m$auxiliaries, c("cash", "mtmed"))
  })
})

test_that("mod_mapping_server defaults direct_var_input to variance when untouched", {
  parsed_stub <- shiny::reactiveVal(parse_csv(fixture("clean_census.csv")))
  shiny::testServer(mod_mapping_server, args = list(i18n = i18n, parsed = parsed_stub), {
    session$setInputs(domain_id = "domain_id", direct_est = "direct_est", direct_var = "direct_var")
    expect_equal(mapping()$direct_var_input, "variance")
  })
})

# ---- mod_method_server -------------------------------------------------------

test_that("mod_method_server defaults to census mode with no variance map", {
  parsed_stub <- shiny::reactiveVal(parse_csv(fixture("clean_survey.csv")))
  mapping_stub <- shiny::reactiveVal(list(
    domain_id = "domain_id", direct_est = "direct_est", direct_var = "direct_var",
    direct_var_input = "variance", n_domain = NA_character_, auxiliaries = c("cash")
  ))
  shiny::testServer(mod_method_server, args = list(i18n = i18n, parsed = parsed_stub, mapping = mapping_stub), {
    r <- method_result()
    expect_equal(r$aux_mode, "census")
    expect_null(r$aux_variance_map)
  })
})

test_that("mod_method_server in survey mode builds an aux-to-variance-column map from inputs", {
  parsed_stub <- shiny::reactiveVal(parse_csv(fixture("clean_survey.csv")))
  mapping_stub <- shiny::reactiveVal(list(
    domain_id = "domain_id", direct_est = "direct_est", direct_var = "direct_var",
    direct_var_input = "variance", n_domain = NA_character_, auxiliaries = c("cash")
  ))
  shiny::testServer(mod_method_server, args = list(i18n = i18n, parsed = parsed_stub, mapping = mapping_stub), {
    session$setInputs(aux_mode = "survey", pair_cash = "var_cash")
    r <- method_result()
    expect_equal(r$aux_mode, "survey")
    expect_equal(r$aux_variance_map[["cash"]], "var_cash")
  })
})

test_that("mod_method_server in survey mode with no pairing selected leaves the auxiliary unpaired (NA)", {
  parsed_stub <- shiny::reactiveVal(parse_csv(fixture("clean_survey.csv")))
  mapping_stub <- shiny::reactiveVal(list(
    domain_id = "domain_id", direct_est = "direct_est", direct_var = "direct_var",
    direct_var_input = "variance", n_domain = NA_character_, auxiliaries = c("cash")
  ))
  shiny::testServer(mod_method_server, args = list(i18n = i18n, parsed = parsed_stub, mapping = mapping_stub), {
    session$setInputs(aux_mode = "survey")
    r <- method_result()
    expect_true(is.na(r$aux_variance_map[["cash"]]))
  })
})

# ---- mod_validate_server: the full real pipeline ----------------------------

test_that("mod_validate_server reaches a clean valid state for a real clean census file", {
  parsed_stub <- shiny::reactiveVal(parse_csv(fixture("clean_census.csv")))
  mapping_stub <- shiny::reactiveVal(list(
    domain_id = "domain_id", direct_est = "direct_est", direct_var = "direct_var",
    direct_var_input = "variance", n_domain = "n", auxiliaries = c("cash", "mtmed")
  ))
  method_stub <- shiny::reactiveVal(list(aux_mode = "census", aux_variance_map = NULL))
  shiny::testServer(
    mod_validate_server,
    args = list(i18n = i18n, parsed = parsed_stub, mapping = mapping_stub, method = method_stub),
    {
      v <- validated()
      expect_true(v$valid)
      expect_equal(length(v$errors), 0)
      expect_equal(v$n_in_sample, 25)
      expect_equal(v$n_out_of_sample, 0)
    }
  )
})

test_that("mod_validate_server correctly validates a real clean survey/ME file with out-of-sample domains", {
  parsed_stub <- shiny::reactiveVal(parse_csv(fixture("clean_survey.csv")))
  mapping_stub <- shiny::reactiveVal(list(
    domain_id = "domain_id", direct_est = "direct_est", direct_var = "direct_var",
    direct_var_input = "variance", n_domain = "n", auxiliaries = c("cash")
  ))
  method_stub <- shiny::reactiveVal(list(aux_mode = "survey", aux_variance_map = list(cash = "var_cash")))
  shiny::testServer(
    mod_validate_server,
    args = list(i18n = i18n, parsed = parsed_stub, mapping = mapping_stub, method = method_stub),
    {
      v <- validated()
      expect_true(v$valid)
      expect_equal(v$n_in_sample, 25)
      expect_equal(v$n_out_of_sample, 3)
      expect_true(all(v$out_of_sample[26:28]))
      expect_false(any(v$out_of_sample[1:25]))
    }
  )
})

test_that("mod_validate_server shows the upload-prompt message, not a blank panel, before any file is chosen", {
  # Regression test for the same silent-req() bug: parsed being genuinely
  # NULL (nothing uploaded yet) must still produce a rendered, translated
  # message -- not an empty output because ready() itself stalled.
  parsed_stub <- shiny::reactiveVal(NULL)
  mapping_stub <- shiny::reactiveVal(list(
    domain_id = NA_character_, direct_est = NA_character_, direct_var = NA_character_,
    direct_var_input = "variance", n_domain = NA_character_, auxiliaries = character(0)
  ))
  method_stub <- shiny::reactiveVal(list(aux_mode = "census", aux_variance_map = NULL))
  shiny::testServer(
    mod_validate_server,
    args = list(i18n = i18n, parsed = parsed_stub, mapping = mapping_stub, method = method_stub),
    {
      expect_false(ready())
      session$flushReact()
      expect_true(grepl("Upload a CSV file", output$feedback$html, fixed = TRUE))
    }
  )
})

test_that("mod_validate_server returns NULL (not ready) until required roles are mapped", {
  parsed_stub <- shiny::reactiveVal(parse_csv(fixture("clean_census.csv")))
  mapping_stub <- shiny::reactiveVal(list(
    domain_id = NA_character_, direct_est = "direct_est", direct_var = "direct_var",
    direct_var_input = "variance", n_domain = NA_character_, auxiliaries = character(0)
  ))
  method_stub <- shiny::reactiveVal(list(aux_mode = "census", aux_variance_map = NULL))
  shiny::testServer(
    mod_validate_server,
    args = list(i18n = i18n, parsed = parsed_stub, mapping = mapping_stub, method = method_stub),
    {
      expect_false(ready())
    }
  )
})

test_that("mod_validate_server flags a real file with a planted duplicate domain_id, through the full pipeline", {
  dupe_path <- tempfile(fileext = ".csv")
  txt <- readLines(fixture("clean_census.csv"))
  txt[3] <- sub("^D02,", "D01,", txt[3])
  writeLines(txt, dupe_path)

  parsed_stub <- shiny::reactiveVal(parse_csv(dupe_path))
  mapping_stub <- shiny::reactiveVal(list(
    domain_id = "domain_id", direct_est = "direct_est", direct_var = "direct_var",
    direct_var_input = "variance", n_domain = "n", auxiliaries = c("cash")
  ))
  method_stub <- shiny::reactiveVal(list(aux_mode = "census", aux_variance_map = NULL))
  shiny::testServer(
    mod_validate_server,
    args = list(i18n = i18n, parsed = parsed_stub, mapping = mapping_stub, method = method_stub),
    {
      v <- validated()
      expect_false(v$valid)
      rules <- vapply(v$errors, function(e) e$rule, character(1))
      expect_true("duplicate_domain_id" %in% rules)
      issue <- v$errors[[which(rules == "duplicate_domain_id")]]
      expect_true(grepl("D01", format_issue(i18n, issue)))
    }
  )
  unlink(dupe_path)
})
