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
    ready <- shiny::reactive({
      e <- estimated()
      !is.null(e) && isTRUE(e$converged)
    })

    diagnostics <- shiny::reactive({
      if (!ready()) return(NULL)
      run_diagnostics(estimated(), validated())
    })

    output$summary <- shiny::renderUI({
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
