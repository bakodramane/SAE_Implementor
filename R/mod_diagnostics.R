#' Diagnostics and report module UI
#'
#' Renders the diagnostics summary (the verdict headline, computed by
#' [run_diagnostics()]/[compute_report_verdict()] -- CLAUDE.md section A7)
#' and mounts `mod_report_ui()`, the report-export controls, from within
#' this view (not a standalone tab -- see section A10).
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator` providing `t()` for translated text.
#' @return A `bslib::card` UI element.
mod_diagnostics_ui <- function(id, i18n) {
  ns <- shiny::NS(id)
  shiny::div(
    id = ns("panel"),
    bslib::card(
      bslib::card_header(i18n$t("Diagnostics and report")),
      bslib::card_body(
        shiny::uiOutput(ns("summary")),
        mod_report_ui(ns("report"), i18n)
      )
    )
  )
}

#' Diagnostics module server
#'
#' Runs [run_diagnostics()] once estimation has converged, and mounts
#' `mod_report_server()` to consume its result. The full diagnostic detail
#' (every plot and table in CLAUDE.md section A7) lives in the exported
#' report itself, built by `mod_report_server`; this view's own summary is
#' deliberately just the verdict headline -- an explorable in-app version
#' of the same evidence is Phase 6's dashboard (section A8), not this
#' phase's job.
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator`.
#' @param parsed Reactive as returned by [mod_upload_server()].
#' @param validated Reactive as returned by [mod_validate_server()].
#' @param estimated Reactive as returned by [mod_estimate_server()].
#' @param selected Reactive as returned by [mod_selection_server()].
#' @param print_css Character, the contents of `inst/report/print.css`,
#'   threaded through to `mod_report_server()` -- see its own
#'   documentation for why this is a parameter rather than read from a
#'   hard-coded path inside that module.
#' @return A reactive returning `NULL` until estimation has converged,
#'   otherwise the result of [run_diagnostics()].
mod_diagnostics_server <- function(id, i18n, parsed, validated, estimated, selected, print_css) {
  shiny::moduleServer(id, function(input, output, session) {
    # Phase S3 wired the spatial model into Selection/Estimation, but
    # run_diagnostics() (Phase 5) was built entirely around the standard/ME
    # fit shape -- extract_in_sample_fit_quantities() (R/fct_diagnostics.R)
    # reads fit$model$gamma, which fit_fh_spatial()'s emdi fit does not
    # carry at all (verified empirically during this phase's development:
    # NULL, not merely absent-by-name), so calling it on a spatial result
    # would not fail loudly -- it would silently produce a mismatched-length
    # gamma vector and propagate wrong numbers downstream, exactly what
    # Principle 1 forbids. Diagnostics/report/dashboard for the spatial
    # model are Phase S4's job (CLAUDE.md's SEBLUP build plan); until then,
    # a spatial fit is refused here with a clear, translated, "not yet"
    # message rather than reaching run_diagnostics() at all.
    is_spatial_fit <- shiny::reactive({
      e <- estimated()
      !is.null(e) && isTRUE(e$converged) && identical(e$method, "fh_spatial")
    })

    ready <- shiny::reactive({
      e <- estimated()
      !is.null(e) && isTRUE(e$converged) && !isTRUE(is_spatial_fit())
    })

    diagnostics <- shiny::reactive({
      if (!ready()) return(NULL)
      run_diagnostics(estimated(), validated())
    })

    output$summary <- shiny::renderUI({
      if (isTRUE(is_spatial_fit())) {
        return(shiny::div(
          class = "text-muted",
          i18n$t("Diagnostics and report for the spatial model are not yet available in this version -- they are planned for a later phase. The Estimation view above already shows the fitted spatial model and its coefficients.")
        ))
      }
      if (!ready()) {
        return(shiny::div(class = "text-muted", i18n$t("Complete estimation before viewing diagnostics.")))
      }
      v <- diagnostics()$verdict
      if (isTRUE(v$leads_with_failure)) {
        shiny::div(class = "text-danger", shiny::strong(i18n$t("Model quality: do not trust this model without further work")))
      } else {
        shiny::div(class = "text-success", shiny::strong(i18n$t("Model quality: passes both checks")))
      }
    })

    mod_report_server("report", i18n, diagnostics, validated, estimated, selected, parsed, print_css)

    diagnostics
  })
}
