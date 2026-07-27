#' Estimation module UI
#'
#' Renders the model-fitting view. Scaffolding only in Phase 1; the real
#' standard and measurement-error Fay–Herriot fits, with MSE, CV, and
#' progress feedback, arrive in Phase 3 (see CLAUDE.md Part B, Phase 3,
#' and section A5).
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator` providing `t()` for translated text.
#' @return A `bslib::card` UI element.
mod_estimate_ui <- function(id, i18n) {
  ns <- shiny::NS(id)
  shiny::div(
    id = ns("panel"),
    bslib::card(
      bslib::card_header(i18n$t("Estimation")),
      bslib::card_body(
        shiny::p(i18n$t("This module will fit the standard Fay–Herriot model or the measurement-error variant, with MSE, CV, and visible progress feedback. Implemented in Phase 3."))
      )
    )
  )
}

#' Estimation module server
#'
#' @param id Character. Module namespace id.
#' @return None. Phase 3 will return a reactive holding the fitted model.
mod_estimate_server <- function(id) {
  shiny::moduleServer(id, function(input, output, session) {
    # Phase 3: standard FH and FH-ME estimators, MSE, CV, progress feedback.
  })
}
