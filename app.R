library(shiny)
library(bslib)
library(shiny.i18n)

for (module_file in list.files("R", pattern = "\\.R$", full.names = TRUE)) {
  source(module_file, local = FALSE)
}

i18n <- Translator$new(translation_json_path = "inst/i18n/translations.json")
i18n$set_translation_language("en")

# Read once here, at the same startup point as i18n's own translation
# file, and threaded through to mod_report_server -- see that module's
# own documentation for why it does not read this path itself.
report_print_css <- paste(readLines("inst/report/print.css"), collapse = "\n")

# The language picker shows each language's own endonym ("English",
# "Français") regardless of the currently selected UI language, per
# standard practice for language switchers -- a reader who cannot read the
# current language must still be able to find their own. This is the one
# deliberate exception to "every UI string goes through i18n$t()": a
# language's name in its own language is not translated content.
language_choices <- c("English" = "en", "Français" = "fr")

ui <- function(request) {
  # usei18n(i18n) must run -- and its use_js() side effect take hold --
  # before ANY i18n$t() call below is evaluated, or that call resolves
  # with private$js still FALSE and returns a plain, non-retranslatable
  # string (see docs/DEVELOPMENT.md). Assigning it here, as the first
  # statement in this function, forces that eagerly; leaving usei18n(i18n)
  # to be discovered lazily as one of many page_navbar() arguments does
  # not reliably do so, since R does not guarantee argument evaluation
  # order and both title= and nav_panel(title = i18n$t(...)) are
  # evaluated ahead of header= in practice.
  i18n_head <- usei18n(i18n)

  page_navbar(
    title = i18n$t("SAE_Implementor"),
    id = "main_nav",
    theme = bs_theme(version = 5),
    header = tagList(
      i18n_head,
      div(
        class = "text-muted px-3 pb-2 small",
        i18n$t("Small area estimation, from CSV to report.")
      )
    ),
    nav_panel(title = i18n$t("Upload"), value = "upload", mod_upload_ui("upload", i18n)),
    nav_panel(title = i18n$t("Column mapping"), value = "mapping", mod_mapping_ui("mapping", i18n)),
    nav_panel(
      title = i18n$t("Method"), value = "method",
      tagList(mod_method_ui("method", i18n), mod_validate_ui("validate", i18n))
    ),
    # Phase S1 (docs/SEBLUP-PLAN.md): spatial input is a data-contract
    # extension, not yet a mode choice -- it only builds and validates the
    # spatial weights matrix W. It does not gate any other tab, and no
    # spatial estimation runs yet (Phase S2). Placed after Method/Validate
    # (needs the resolved domain_id set) and before Auxiliary selection.
    nav_panel(title = i18n$t("Spatial input (optional)"), value = "spatial", mod_spatial_ui("spatial", i18n)),
    nav_panel(title = i18n$t("Auxiliary selection"), value = "selection", mod_selection_ui("selection", i18n)),
    nav_panel(title = i18n$t("Estimation"), value = "estimate", mod_estimate_ui("estimate", i18n)),
    nav_panel(title = i18n$t("Diagnostics and report"), value = "diagnostics", mod_diagnostics_ui("diagnostics", i18n)),
    nav_panel(title = i18n$t("Dashboard"), value = "dashboard", mod_dashboard_ui("dashboard", i18n)),
    nav_spacer(),
    nav_item(
      div(
        class = "d-flex align-items-center gap-2 pe-2",
        span(i18n$t("Language"), class = "small text-muted"),
        selectInput(
          inputId = "selected_language",
          label = NULL,
          choices = language_choices,
          selected = i18n$get_key_translation(),
          width = "130px"
        )
      )
    )
  )
}

server <- function(input, output, session) {
  observeEvent(input$selected_language, {
    shiny.i18n::update_lang(input$selected_language, session)
  })

  parsed <- mod_upload_server("upload", i18n)
  mapping <- mod_mapping_server("mapping", i18n, parsed)
  method <- mod_method_server("method", i18n, parsed, mapping)
  # validated is the Phase 2 intake pipeline's end product: NULL until
  # required roles are mapped, otherwise the full validate_data() result.
  validated <- mod_validate_server("validate", i18n, parsed, mapping, method)

  # spatial is Phase S1's end product (docs/SEBLUP-PLAN.md): NULL until the
  # spatial input is complete enough to validate, otherwise
  # validate_spatial_input()'s result (errors/warnings/valid, and, when
  # valid, W keyed to domain_id). Consumed by fit_fh_spatial() (Phase S2)
  # and, since Phase S3, by mod_selection_server()/mod_estimate_server()
  # (to fit the spatial model) and internally by mod_spatial_server() itself
  # (to render the Moran's I diagnostic once W is valid).
  spatial <- mod_spatial_server("spatial", i18n, validated)

  # selected is the Phase 4 selection core's end product: NULL until the
  # user runs selection, otherwise select_auxiliaries_with_contrast()'s
  # result (primary/contrast/divergence). mod_estimate_server falls back
  # to every mapped auxiliary when this is NULL or unconverged.
  # Phase S3 threads method (for correlation) and spatial (for W) into both
  # Selection and Estimation, so either can dispatch to fit_fh_spatial()
  # via the shared resolve_method_key() (R/fct_estimate.R) exactly as they
  # already dispatch to fit_fh_standard()/fit_fh_me().
  selected <- mod_selection_server("selection", i18n, validated, method, spatial)
  # estimated is the Phase 3 estimation core's end product: NULL until the
  # user runs estimation, otherwise the uniform fit_fh_standard()/
  # fit_fh_me()/fit_fh_spatial() result. Phase 5 (diagnostics) is its first
  # reader; Phase S3 amended that reader to refuse a spatial result
  # gracefully until Phase S4 (see R/mod_diagnostics.R).
  estimated <- mod_estimate_server("estimate", i18n, validated, method, spatial, selected)
  # diagnosed is the Phase 5 diagnostics core's end product: NULL until
  # estimation has converged, otherwise run_diagnostics()'s result.
  # mod_diagnostics_server also mounts mod_report_server, which consumes
  # this reactive to build the exportable HTML report and settings JSON.
  # Not yet consumed elsewhere -- Phase 6 (dashboard) is its next reader.
  diagnosed <- mod_diagnostics_server("diagnostics", i18n, parsed, validated, estimated, selected, report_print_css)
  # Phase 6: the interactive dashboard reads the same converged-estimation/
  # diagnostics reactives as mod_diagnostics_server, not a second copy of
  # the pipeline -- see R/mod_dashboard.R.
  mod_dashboard_server("dashboard", i18n, estimated, diagnosed)
}

shinyApp(ui, server)
