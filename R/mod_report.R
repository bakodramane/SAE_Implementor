#' Report module UI
#'
#' Renders the report-generation controls: a "Generate report" button, a
#' status line, and (once a report exists) download buttons for the
#' self-contained HTML report and the reproducible-settings JSON export
#' (CLAUDE.md section A7). Mounted within `mod_diagnostics_ui()`, not a
#' standalone tab -- see section A10.
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator` providing `t()` for translated text.
#' @return A `shiny::tagList`.
mod_report_ui <- function(id, i18n) {
  ns <- shiny::NS(id)
  shiny::tagList(
    shiny::uiOutput(ns("controls")),
    shiny::uiOutput(ns("downloads"))
  )
}

#' Report module server
#'
#' Builds the report on demand (never automatically on every diagnostics
#' change, since it involves several plots and the three-second progress
#' rule applies -- CLAUDE.md section A3), via [build_report()], and offers
#' it for download alongside [build_settings_export()]'s reproducible
#' settings JSON. PDF export is the browser's own print function against
#' the downloaded HTML file's embedded print stylesheet (`inst/report/
#' print.css`), not a second server-generated file -- see CLAUDE.md
#' section A7's note on why there is no Pandoc/Quarto/LaTeX rendering
#' path available at runtime.
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator`.
#' @param diagnostics Reactive as returned by [mod_diagnostics_server()].
#' @param validated Reactive as returned by [mod_validate_server()].
#' @param estimated Reactive as returned by [mod_estimate_server()].
#' @param selected Reactive as returned by [mod_selection_server()].
#' @param parsed Reactive as returned by [mod_upload_server()].
#' @param print_css Character, the contents of `inst/report/print.css`.
#'   Read once by `app.R` (the same convention as `i18n`'s own
#'   `translation_json_path`) and passed in, rather than read from a
#'   hard-coded relative path inside this module -- that path resolves
#'   fine under `shiny::runApp()` (working directory is the app root) but
#'   not under `shiny::testServer()` inside `testthat::test_dir()`, which
#'   changes the working directory during test execution (confirmed
#'   directly during Phase 5 development: every other test file that
#'   reads a real repository file already routes around this via
#'   `testthat::test_path()`, which is testthat-only and unusable from
#'   inside application code).
#' @return None. Renders download controls as a side effect.
mod_report_server <- function(id, i18n, diagnostics, validated, estimated, selected, parsed, print_css) {
  shiny::moduleServer(id, function(input, output, session) {
    ns <- session$ns

    meta <- shiny::reactive({
      p <- parsed()
      v <- validated()
      e <- estimated()
      list(
        file_name = p$file_name, file_hash = p$file_hash, row_count = nrow(v$data),
        mode_label_key = get_estimation_method(e$method)$label_key,
        run_date = format(Sys.Date()), app_version = as.character(utils::packageVersion("shiny"))
      )
    })

    report_html <- shiny::reactiveVal(NULL)

    output$controls <- shiny::renderUI({
      if (is.null(diagnostics())) {
        return(shiny::div(class = "text-muted", i18n$t("Complete estimation before generating a report.")))
      }
      shiny::actionButton(ns("generate"), i18n$t("Generate report"), class = "btn-primary")
    })

    shiny::observeEvent(input$generate, {
      d <- diagnostics()
      shiny::req(d)
      shiny::withProgress(message = i18n$t("Building the report..."), value = 0.2, {
        shiny::incProgress(0.2, detail = i18n$t("Computing diagnostics..."))
        html <- build_report(d, meta(), i18n, selection = selected(), print_css = print_css)
        shiny::incProgress(0.6, detail = i18n$t("Rendering plots..."))
        report_html(html)
      })
    })

    output$downloads <- shiny::renderUI({
      if (is.null(report_html())) {
        return(shiny::div(class = "text-muted", i18n$t("No report has been generated yet.")))
      }
      shiny::tagList(
        shiny::div(class = "text-success", i18n$t("Report generated. Use the buttons below to download it.")),
        shiny::downloadButton(ns("download_html"), i18n$t("Download report (HTML)")),
        shiny::downloadButton(ns("download_settings"), i18n$t("Download settings (JSON)")),
        shiny::p(
          class = "text-muted small",
          i18n$t("To export as PDF, open the downloaded HTML report in your browser and use its print function, then choose \"Save as PDF\".")
        )
      )
    })

    output$download_html <- shiny::downloadHandler(
      filename = function() "sae_report.html",
      content = function(file) writeLines(report_html(), file)
    )

    output$download_settings <- shiny::downloadHandler(
      filename = function() "sae_settings.json",
      content = function(file) writeLines(build_settings_export(validated(), estimated(), selected()), file)
    )
  })
}
