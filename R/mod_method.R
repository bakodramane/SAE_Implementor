#' Method module UI
#'
#' Renders the census-versus-survey auxiliary mode selector, and (in survey
#' mode) the auxiliary-variance pairing interface. See CLAUDE.md section
#' A5.3.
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
      bslib::card_body(shiny::uiOutput(ns("method_ui")))
    )
  )
}

#' Method module server
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator`.
#' @param parsed Reactive as returned by [mod_upload_server()].
#' @param mapping Reactive as returned by [mod_mapping_server()].
#' @return A reactive list: `aux_mode` (`"census"`/`"survey"`) and
#'   `aux_variance_map` (named list, auxiliary to paired sampling-variance
#'   column, `NA_character_` where unset; `NULL` in census mode).
mod_method_server <- function(id, i18n, parsed, mapping) {
  shiny::moduleServer(id, function(input, output, session) {
    ns <- session$ns

    output$method_ui <- shiny::renderUI({
      shiny::req(mapping())
      shiny::tagList(
        shiny::radioButtons(
          ns("aux_mode"), i18n$t("Where do your auxiliary variables come from?"),
          choices = stats::setNames(
            c("census", "survey"),
            c(
              i18n$t("A complete census or administrative register (values known exactly)"),
              i18n$t("A sample survey or sample-based census (values are themselves estimates)")
            )
          ),
          selected = "census"
        ),
        shiny::uiOutput(ns("pairing_ui"))
      )
    })

    output$pairing_ui <- shiny::renderUI({
      shiny::req(identical(input$aux_mode, "survey"))
      p <- parsed()
      shiny::req(p)
      shiny::req(isTRUE(p$ok))
      auxs <- mapping()$auxiliaries
      if (length(auxs) == 0) return(NULL)
      cols <- names(p$data)

      shiny::tagList(
        shiny::p(i18n$t("Assign the column giving each auxiliary's own sampling variance. This is never guessed silently -- confirm or change each one.")),
        lapply(auxs, function(aux) {
          guess <- guess_variance_pairing(aux, cols)
          shiny::selectInput(
            ns(paste0("pair_", aux)),
            sprintf(i18n$t("Sampling-variance column for \"%s\""), aux),
            choices = c("", cols), selected = if (is.na(guess)) "" else guess
          )
        })
      )
    })

    method_result <- shiny::reactive({
      shiny::req(mapping())
      mode <- if (is.null(input$aux_mode)) "census" else input$aux_mode
      variance_map <- NULL
      if (identical(mode, "survey")) {
        auxs <- mapping()$auxiliaries
        variance_map <- stats::setNames(
          lapply(auxs, function(aux) {
            v <- input[[paste0("pair_", aux)]]
            if (is.null(v) || !nzchar(v)) NA_character_ else v
          }),
          auxs
        )
      }
      list(aux_mode = mode, aux_variance_map = variance_map)
    })
    method_result
  })
}
