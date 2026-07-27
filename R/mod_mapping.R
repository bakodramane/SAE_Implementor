#' Column mapping module UI
#'
#' Renders the column-role assignment view. Scaffolding only in Phase 1;
#' real role assignment with automatic guesses arrives in Phase 2 (see
#' CLAUDE.md Part B, Phase 2, and section A4).
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator` providing `t()` for translated text.
#' @return A `bslib::card` UI element.
mod_mapping_ui <- function(id, i18n) {
  ns <- shiny::NS(id)
  shiny::div(
    id = ns("panel"),
    bslib::card(
      bslib::card_header(i18n$t("Column mapping")),
      bslib::card_body(
        shiny::p(i18n$t("This module will let you assign column roles (domain identifier, direct estimate, sampling variance, sample size, auxiliaries) with sensible automatic guesses you can override. Implemented in Phase 2."))
      )
    )
  )
}

#' Column mapping module server
#'
#' @param id Character. Module namespace id.
#' @return None. Phase 2 will return a reactive holding the role assignment.
mod_mapping_server <- function(id) {
  shiny::moduleServer(id, function(input, output, session) {
    # Phase 2: column-role assignment interface with automatic guesses.
  })
}
