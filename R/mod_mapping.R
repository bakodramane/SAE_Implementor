#' Column mapping module UI
#'
#' Renders the column-role assignment view. The selectors themselves are
#' built dynamically once a file is parsed (see the server function), since
#' the choices are the uploaded file's own column names.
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
      bslib::card_body(shiny::uiOutput(ns("mapping_ui")))
    )
  )
}

#' Column mapping module server
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator`.
#' @param parsed Reactive as returned by [mod_upload_server()].
#' @return A reactive list: `domain_id`, `direct_est`, `direct_var`,
#'   `direct_var_input` (`"variance"`/`"se"`), `n_domain`, `auxiliaries`
#'   (character vector, possibly empty). Any unset single-column role is
#'   `NA_character_`, matching [guess_column_roles()]'s contract.
mod_mapping_server <- function(id, i18n, parsed) {
  shiny::moduleServer(id, function(input, output, session) {
    ns <- session$ns

    output$mapping_ui <- shiny::renderUI({
      p <- parsed()
      shiny::req(p)
      shiny::req(isTRUE(p$ok))
      cols <- names(p$data)
      guesses <- guess_column_roles(cols)
      sel <- function(x) if (is.na(x)) "" else x

      shiny::tagList(
        shiny::selectInput(ns("domain_id"), i18n$t("Domain identifier"), choices = c("", cols), selected = sel(guesses$domain_id)),
        shiny::selectInput(ns("direct_est"), i18n$t("Direct estimate"), choices = c("", cols), selected = sel(guesses$direct_est)),
        shiny::selectInput(ns("direct_var"), i18n$t("Sampling variance or standard error"), choices = c("", cols), selected = sel(guesses$direct_var)),
        shiny::radioButtons(
          ns("direct_var_input"), i18n$t("Does that column hold a variance or a standard error?"),
          choices = stats::setNames(c("variance", "se"), c(i18n$t("Variance"), i18n$t("Standard error (will be squared automatically)"))),
          selected = "variance"
        ),
        shiny::selectInput(ns("n_domain"), i18n$t("Sample size per domain (optional)"), choices = c("", cols), selected = sel(guesses$n_domain)),
        shiny::selectizeInput(ns("auxiliaries"), i18n$t("Auxiliary variables"), choices = cols, multiple = TRUE)
      )
    })

    mapping <- shiny::reactive({
      blank_to_na <- function(x) if (is.null(x) || !nzchar(x)) NA_character_ else x
      list(
        domain_id = blank_to_na(input$domain_id),
        direct_est = blank_to_na(input$direct_est),
        direct_var = blank_to_na(input$direct_var),
        direct_var_input = if (is.null(input$direct_var_input)) "variance" else input$direct_var_input,
        n_domain = blank_to_na(input$n_domain),
        auxiliaries = if (is.null(input$auxiliaries)) character(0) else input$auxiliaries
      )
    })
    mapping
  })
}
