# Server-level tests for mod_estimate_server, including its genuine idle
# states (CLAUDE.md section A11's idle-state rule): before validation is
# complete, and after validation is complete but before the user has
# clicked "Run estimation" -- neither of which any happy-path test would
# otherwise visit.

# Deliberately not library(emdi): see the matching comment in
# test-estimate-fh-standard.R.
data("eusilcA_smpAgg", package = "emdi", envir = environment())
data("eusilcA_popAgg", package = "emdi", envir = environment())
data("eusilcA_prox", package = "emdi", envir = environment())

i18n <- shiny.i18n::Translator$new(
  translation_json_path = testthat::test_path("..", "..", "inst", "i18n", "translations.json")
)
i18n$set_translation_language("en")

mk_validated_census <- function() {
  list(
    data = eusilcA_smpAgg,
    roles = list(domain_id = "Domain", direct_est = "Mean", direct_var = "Var_Mean",
                 n_domain = NA_character_, auxiliaries = c("Cash", "MTMED")),
    direct_var_input = "variance", direct_var_values = eusilcA_smpAgg$Var_Mean,
    aux_mode = "census", aux_variance_map = NULL,
    out_of_sample = is.na(eusilcA_smpAgg$Mean), n_in_sample = 94, n_out_of_sample = 0,
    errors = list(), warnings = list(), valid = TRUE
  )
}

# Phase S3: mod_estimate_server() now also takes `method` (for `correlation`)
# and `spatial` (the validated spatial input). Every call below stubs both,
# exactly as app.R now supplies them -- `method_stub`'s `correlation`
# defaults to "no" so every pre-S3 test below is otherwise unaffected.
mk_method_stub <- function(aux_mode = "census", correlation = "no", aux_variance_map = NULL) {
  shiny::reactiveVal(list(aux_mode = aux_mode, aux_variance_map = aux_variance_map, correlation = correlation))
}

test_that("before validation is complete: no run control, and the estimate reactive is NULL", {
  validated_stub <- shiny::reactiveVal(NULL)
  shiny::testServer(
    mod_estimate_server,
    args = list(i18n = i18n, validated = validated_stub, method = mk_method_stub(), spatial = shiny::reactiveVal(NULL)),
    {
      session$flushReact()
      expect_null(result())
      expect_true(grepl("Complete intake and validation", output$controls$html, fixed = TRUE))
      expect_false(grepl("Run estimation", output$controls$html, fixed = TRUE))
      expect_true(grepl("No estimation has been run yet", output$results$html, fixed = TRUE))
    }
  )
})

test_that("validation complete but estimation not yet run: run control present, result still NULL", {
  validated_stub <- shiny::reactiveVal(mk_validated_census())
  shiny::testServer(
    mod_estimate_server,
    args = list(i18n = i18n, validated = validated_stub, method = mk_method_stub(), spatial = shiny::reactiveVal(NULL)),
    {
      session$flushReact()
      expect_null(result())
      expect_true(grepl("Run estimation", output$controls$html, fixed = TRUE))
      expect_true(grepl("No estimation has been run yet", output$results$html, fixed = TRUE))
    }
  )
})

test_that("clicking run dispatches to fit_fh_standard for census mode and populates the result", {
  validated_stub <- shiny::reactiveVal(mk_validated_census())
  shiny::testServer(
    mod_estimate_server,
    args = list(i18n = i18n, validated = validated_stub, method = mk_method_stub(), spatial = shiny::reactiveVal(NULL)),
    {
      session$setInputs(variance_method = "reml")
      session$setInputs(run = 1)
      r <- result()
      expect_true(r$converged)
      expect_equal(r$method, "fh_standard")
      expect_true(grepl("Estimated coefficients", output$results$html, fixed = TRUE))
    }
  )
})

test_that("clicking run dispatches to fit_fh_me for survey mode", {
  validated_survey <- mk_validated_census()
  validated_survey$aux_mode <- "survey"
  validated_survey$aux_variance_map <- list(Cash = "Var_Cash")
  validated_survey$roles$auxiliaries <- "Cash"
  validated_stub <- shiny::reactiveVal(validated_survey)

  shiny::testServer(
    mod_estimate_server,
    args = list(
      i18n = i18n, validated = validated_stub,
      method = mk_method_stub(aux_mode = "survey", aux_variance_map = list(Cash = "Var_Cash")),
      spatial = shiny::reactiveVal(NULL)
    ),
    {
      session$setInputs(run = 1)
      r <- result()
      expect_true(r$converged)
      expect_equal(r$method, "fh_me")
    }
  )
})

# ---- Phase S3: spatial-axis dispatch and the UI-layer conflict block -------

test_that("clicking run dispatches to fit_fh_spatial when the spatial axis is selected, with a validated spatial input", {
  combined_data <- emdi::combine_data(
    pop_data = eusilcA_popAgg, pop_domains = "Domain",
    smp_data = eusilcA_smpAgg, smp_domains = "Domain"
  )
  smp_domain_order <- as.character(eusilcA_smpAgg$Domain)
  w_keyed <- as.matrix(eusilcA_prox)
  dimnames(w_keyed) <- list(smp_domain_order, smp_domain_order)

  validated_stub <- shiny::reactiveVal(list(
    data = combined_data,
    roles = list(domain_id = "Domain", direct_est = "Mean", direct_var = "Var_Mean",
                 n_domain = NA_character_, auxiliaries = c("cash", "self_empl")),
    direct_var_input = "variance", direct_var_values = combined_data$Var_Mean,
    aux_mode = "census", aux_variance_map = NULL,
    out_of_sample = is.na(combined_data$Mean), n_in_sample = sum(!is.na(combined_data$Mean)),
    n_out_of_sample = sum(is.na(combined_data$Mean)),
    errors = list(), warnings = list(), valid = TRUE
  ))
  spatial_stub <- shiny::reactiveVal(list(valid = TRUE, W = w_keyed, w_domain_ids = smp_domain_order))

  shiny::testServer(
    mod_estimate_server,
    args = list(
      i18n = i18n, validated = validated_stub,
      method = mk_method_stub(correlation = "spatial"), spatial = spatial_stub
    ),
    {
      session$flushReact()
      expect_true(grepl("Run estimation", output$controls$html, fixed = TRUE))
      session$setInputs(variance_method = "reml")
      session$setInputs(run = 1)
      r <- result()
      expect_true(r$converged)
      expect_equal(r$method, "fh_spatial")
      expect_true("has_mse" %in% names(r$estimates))
    }
  )
})

test_that("the spatial+measurement-error conflict is blocked in the UI layer: no run control, no fit attempted", {
  validated_survey <- mk_validated_census()
  validated_survey$aux_mode <- "survey"
  validated_survey$aux_variance_map <- list(Cash = "Var_Cash")
  validated_survey$roles$auxiliaries <- "Cash"
  validated_stub <- shiny::reactiveVal(validated_survey)

  shiny::testServer(
    mod_estimate_server,
    args = list(
      i18n = i18n, validated = validated_stub,
      method = mk_method_stub(aux_mode = "survey", correlation = "spatial", aux_variance_map = list(Cash = "Var_Cash")),
      spatial = shiny::reactiveVal(NULL)
    ),
    {
      session$flushReact()
      expect_false(grepl("Run estimation", output$controls$html, fixed = TRUE))
      expect_true(grepl("cannot be combined", output$controls$html, fixed = TRUE))
      # Clicking a run button that was never rendered has no run handler
      # bound to fire it in a real browser; testServer still permits
      # setInputs on any id, so this additionally proves the observer
      # itself refuses to run rather than merely relying on the button
      # being hidden.
      session$setInputs(run = 1)
      expect_null(result())
    }
  )
})

test_that("the spatial model without a validated spatial input shows the specific missing-input message, and even a forced run is refused gracefully (defence in depth: fit_fh_spatial()'s own guard, not merely the hidden button)", {
  validated_stub <- shiny::reactiveVal(mk_validated_census())
  shiny::testServer(
    mod_estimate_server,
    args = list(
      i18n = i18n, validated = validated_stub,
      method = mk_method_stub(correlation = "spatial"), spatial = shiny::reactiveVal(NULL)
    ),
    {
      session$flushReact()
      expect_false(grepl("Run estimation", output$controls$html, fixed = TRUE))
      expect_true(grepl("requires a validated spatial weights matrix", output$controls$html, fixed = TRUE))
      # No real browser can click a button that was never rendered, but
      # testServer permits setInputs on any id regardless -- this proves
      # fit_fh_spatial()'s own "fh_spatial_missing_input" guard (Phase S2)
      # still catches a forced run gracefully, rather than crashing.
      session$setInputs(run = 1)
      r <- result()
      expect_false(r$converged)
      expect_equal(r$error$rule, "fh_spatial_missing_input")
    }
  )
})
