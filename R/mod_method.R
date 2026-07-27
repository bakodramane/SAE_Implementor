#' Method module UI
#'
#' Renders the census-versus-survey auxiliary mode selector. Scaffolding
#' only in Phase 1; the real question, phrased in survey-practitioner
#' language, and the auxiliary-variance pairing interface it reveals arrive
#' in Phase 2 (see CLAUDE.md Part B, Phase 2, and section A5.3).
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator` providing `t()` for translated text.
#' @return A `bslib::card` UI element.
mod_method_ui <- function(id, i18n) {
  ns <- shiny::NS(id)
  shiny::div(
    id = ns("panel"),
    bslib::card(
      bslib::card_header(i18n$t("Method")),
      bslib::card_body(
        shiny::p(i18n$t("This module will ask where your auxiliary variables come from — a complete census or register, or a sample survey — and reveal the auxiliary-variance pairing interface when needed. Implemented in Phase 2."))
      )
    )
  )
}

#' Method module server
#'
#' @param id Character. Module namespace id.
#' @return None. Phase 2 will return a reactive holding the selected mode.
mod_method_server <- function(id) {
  shiny::moduleServer(id, function(input, output, session) {
    # Phase 2: census-versus-survey auxiliary mode selector (A5.3).
  })
}
