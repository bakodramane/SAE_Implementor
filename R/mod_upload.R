#' Upload module UI
#'
#' Renders the CSV upload view: a file input, a status line reporting the
#' detected encoding and delimiter (or a translated, actionable error if
#' parsing failed -- see [parse_csv()]), and a preview of the parsed data.
#' See CLAUDE.md Part B, Phase 2, and section A4.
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
        shiny::fileInput(ns("file"), i18n$t("Choose your prepared CSV file"), accept = c(".csv", ".txt")),
        shiny::uiOutput(ns("status")),
        shiny::tableOutput(ns("preview"))
      )
    )
  )
}

#' Upload module server
#'
#' @param id Character. Module namespace id.
#' @return A reactive returning `NULL` before a file is chosen, otherwise the
#'   list returned by [parse_csv()] (`ok`, and either `data`/`encoding`/
#'   `delimiter` or `key`/`params`), plus `file_name` (the original
#'   uploaded file name) and `file_hash` (an MD5 digest of its contents,
#'   via base R's `tools::md5sum()` -- adequate for the run-metadata
#'   reproducibility check in CLAUDE.md section A7, which needs only to
#'   confirm the same input file was used, not any cryptographic
#'   property, so it introduces no new dependency).
mod_upload_server <- function(id, i18n) {
  shiny::moduleServer(id, function(input, output, session) {
    parsed <- shiny::reactive({
      # Deliberately not shiny::req(input$file): req() would raise a
      # SILENT stop that propagates into every downstream reactive that
      # calls parsed() (mod_validate's "ready" check in particular),
      # leaving them equally silently stalled with no way to distinguish
      # "no file yet" from "still computing". An explicit NULL is a value
      # downstream code can actually branch on.
      if (is.null(input$file)) {
        return(NULL)
      }
      result <- parse_csv(input$file$datapath)
      result$file_name <- input$file$name
      result$file_hash <- unname(tools::md5sum(input$file$datapath))
      result
    })

    output$status <- shiny::renderUI({
      p <- parsed()
      shiny::req(p)
      if (isTRUE(p$ok)) {
        shiny::div(
          class = "text-success",
          sprintf(
            i18n$t("Parsed %d row(s) and %d column(s). Detected encoding: %s. Detected delimiter: \"%s\"."),
            nrow(p$data), ncol(p$data), p$encoding, p$delimiter
          )
        )
      } else {
        shiny::div(class = "text-danger", format_issue(i18n, p))
      }
    })

    output$preview <- shiny::renderTable({
      p <- parsed()
      shiny::req(p)
      shiny::req(isTRUE(p$ok))
      utils::head(p$data, 10)
    })

    parsed
  })
}
