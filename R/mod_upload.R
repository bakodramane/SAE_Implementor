#' Upload module UI
#'
#' Renders the CSV upload view. Scaffolding only in Phase 1; real upload,
#' encoding/delimiter detection, and preview arrive in Phase 2 (see
#' CLAUDE.md Part B, Phase 2).
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator` providing `t()` for translated text.
#' @return A `bslib::card` UI element.
mod_upload_ui <- function(id, i18n) {
  ns <- shiny::NS(id)
  shiny::div(
    id = ns("panel"),
    bslib::card(
      bslib::card_header(i18n$t("Upload")),
      bslib::card_body(
        shiny::p(i18n$t("This module will let you upload your prepared CSV file, detect its encoding and delimiter, and preview the parsed data. Implemented in Phase 2."))
      )
    )
  )
}

#' Upload module server
#'
#' @param id Character. Module namespace id.
#' @return None. Phase 2 will return a reactive holding the parsed data.
mod_upload_server <- function(id) {
  shiny::moduleServer(id, function(input, output, session) {
    # Phase 2: CSV upload, encoding/delimiter detection, preview.
  })
}
