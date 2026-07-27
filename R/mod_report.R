#' Report module UI
#'
#' Renders the report-generation controls (settings export, HTML/PDF
#' download) mounted within the diagnostics view. Not a standalone
#' navigation tab — see CLAUDE.md section A10. Scaffolding only in
#' Phase 1; the real bilingual Quarto report arrives in Phase 5 (see
#' CLAUDE.md Part B, Phase 5, and section A7).
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator` providing `t()` for translated text.
#' @return A `shiny::uiOutput` placeholder for report controls.
mod_report_ui <- function(id, i18n) {
  ns <- shiny::NS(id)
  shiny::uiOutput(ns("controls"))
}

#' Report module server
#'
#' @param id Character. Module namespace id.
#' @return None. Phase 5 will render and offer the report for download.
mod_report_server <- function(id) {
  shiny::moduleServer(id, function(input, output, session) {
    # Phase 5: bilingual Quarto report, HTML and PDF, settings export.
  })
}
