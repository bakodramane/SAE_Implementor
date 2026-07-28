#' Validation module UI
#'
#' Renders validation feedback (errors and warnings). Mounted at the bottom
#' of the Method view (see `app.R`), since that is the point in the intake
#' flow where every input [validate_data()] needs -- the parsed data, the
#' column mapping, and the census-or-survey mode with its auxiliary-variance
#' pairing -- has actually been supplied. Not a standalone navigation tab --
#' see CLAUDE.md section A10.
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator` providing `t()` for translated text.
#' @return A `shiny::uiOutput` placeholder for validation feedback.
mod_validate_ui <- function(id, i18n) {
  ns <- shiny::NS(id)
  shiny::uiOutput(ns("feedback"))
}

#' Validation module server
#'
#' Runs [validate_data()] once the upload, mapping, and method reactives are
#' all in a complete-enough state to do so, and renders the resulting
#' errors and warnings (each translated via [format_issue()]) or a
#' plain-language status explaining what is still missing.
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator`.
#' @param parsed Reactive as returned by [mod_upload_server()].
#' @param mapping Reactive as returned by [mod_mapping_server()].
#' @param method Reactive as returned by [mod_method_server()].
#' @return A reactive returning `NULL` until the upload and mapping are
#'   complete enough to validate, otherwise the list returned by
#'   [validate_data()].
mod_validate_server <- function(id, i18n, parsed, mapping, method) {
  shiny::moduleServer(id, function(input, output, session) {
    ready <- shiny::reactive({
      p <- parsed()
      m <- mapping()
      !is.null(p) && isTRUE(p$ok) && !is.null(m) &&
        !is.na(m$domain_id) && !is.na(m$direct_est) && !is.na(m$direct_var)
    })

    validated <- shiny::reactive({
      if (!ready()) return(NULL)
      m <- mapping()
      md <- method()
      validate_data(
        data = parsed()$data,
        roles = list(
          domain_id = m$domain_id, direct_est = m$direct_est, direct_var = m$direct_var,
          n_domain = m$n_domain, auxiliaries = m$auxiliaries
        ),
        direct_var_input = m$direct_var_input,
        aux_mode = md$aux_mode,
        aux_variance_map = md$aux_variance_map
      )
    })

    output$feedback <- shiny::renderUI({
      if (!ready()) {
        p <- parsed()
        msg <- if (is.null(p)) {
          i18n$t("Upload a CSV file and complete the column mapping to see validation results here.")
        } else if (!isTRUE(p$ok)) {
          i18n$t("Fix the upload error above before continuing.")
        } else {
          i18n$t("Complete the column mapping (domain identifier, direct estimate, and sampling variance) to run validation.")
        }
        return(shiny::div(class = "text-muted", msg))
      }

      v <- validated()
      shiny::tagList(
        if (length(v$errors) > 0) {
          shiny::tagList(
            shiny::h5(class = "text-danger", sprintf(i18n$t("%d error(s) found. Fix these before proceeding:"), length(v$errors))),
            shiny::tags$ul(lapply(v$errors, function(e) shiny::tags$li(format_issue(i18n, e))))
          )
        },
        if (length(v$warnings) > 0) {
          shiny::tagList(
            shiny::h5(class = "text-warning", sprintf(i18n$t("%d warning(s):"), length(v$warnings))),
            shiny::tags$ul(lapply(v$warnings, function(w) shiny::tags$li(format_issue(i18n, w))))
          )
        },
        if (v$valid) {
          shiny::div(
            class = "text-success",
            sprintf(
              i18n$t("Validated: %d in-sample domain(s), %d out-of-sample domain(s)."),
              v$n_in_sample, v$n_out_of_sample
            )
          )
        }
      )
    })

    validated
  })
}
