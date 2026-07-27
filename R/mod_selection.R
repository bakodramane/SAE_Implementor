#' Auxiliary selection module UI
#'
#' Renders the automatic auxiliary variable selection view. Scaffolding
#' only in Phase 1; the real selection path, force-include/exclude
#' controls, and signal-to-noise display arrive in Phase 4 (see
#' CLAUDE.md Part B, Phase 4, and section A6).
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator` providing `t()` for translated text.
#' @return A `bslib::card` UI element.
mod_selection_ui <- function(id, i18n) {
  ns <- shiny::NS(id)
  shiny::div(
    id = ns("panel"),
    bslib::card(
      bslib::card_header(i18n$t("Auxiliary selection")),
      bslib::card_body(
        shiny::p(i18n$t("This module will run automatic auxiliary variable selection, with the full selection path recorded and inspectable, and force-include or force-exclude controls. Implemented in Phase 4."))
      )
    )
  )
}

#' Auxiliary selection module server
#'
#' @param id Character. Module namespace id.
#' @return None. Phase 4 will return a reactive holding the selection path.
mod_selection_server <- function(id) {
  shiny::moduleServer(id, function(input, output, session) {
    # Phase 4: selection criteria, search strategies, force-include/exclude.
  })
}
