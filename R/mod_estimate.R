#' Estimation module UI
#'
#' Renders the model-fitting view: run controls, a results summary, and
#' (once a fit succeeds) the coefficient table and an estimates preview.
#' See CLAUDE.md Part B, Phase 3, and section A5.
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
        shiny::uiOutput(ns("controls")),
        shiny::uiOutput(ns("results")),
        shiny::tableOutput(ns("coefficients_table")),
        shiny::tableOutput(ns("estimates_preview"))
      )
    )
  )
}

#' Estimation module server
#'
#' Dispatches to the registered estimation method matching
#' `validated()$aux_mode` (CLAUDE.md section A5.4's registry), with real
#' progress feedback for the fitting step (mandatory per the Phase 1
#' amendment): every estimation and MSE computation runs inside
#' `shiny::withProgress()`, incremented per jackknife replicate when the
#' method reports one (see [fit_fh_me()]).
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator`.
#' @param validated Reactive as returned by [mod_validate_server()].
#' @param selection Optional reactive as returned by
#'   [mod_selection_server()]. When it holds a converged selection result,
#'   estimation runs on `selection()$primary$auxiliaries` (the actively
#'   selected subset) rather than every originally mapped auxiliary; if
#'   selection has not been run yet (or its last run failed), estimation
#'   falls back to `validated()$roles$auxiliaries` unchanged, so this
#'   module remains fully usable on its own, exactly as in Phase 3.
#' @return A reactive returning `NULL` until an estimation has been run,
#'   otherwise the uniform result list documented at
#'   [build_estimation_result()] / [build_estimation_error()].
mod_estimate_server <- function(id, i18n, validated, selection = NULL) {
  shiny::moduleServer(id, function(input, output, session) {
    ns <- session$ns

    ready <- shiny::reactive({
      v <- validated()
      !is.null(v) && isTRUE(v$valid)
    })

    # The subset of auxiliaries estimation actually runs on: the Phase 4
    # selection's chosen subset when one is available and converged,
    # otherwise every auxiliary the user mapped in Phase 2 (Phase 3's
    # original behaviour, preserved so estimation never requires
    # selection to have been run first).
    active_auxiliaries <- shiny::reactive({
      v <- validated()
      if (is.null(v)) return(character(0))
      sel <- if (is.null(selection)) NULL else selection()
      if (!is.null(sel) && isTRUE(sel$primary$converged)) sel$primary$auxiliaries else v$roles$auxiliaries
    })

    output$controls <- shiny::renderUI({
      if (!ready()) {
        return(shiny::div(
          class = "text-muted",
          i18n$t("Complete intake and validation (Upload, Column mapping, Method) before running estimation.")
        ))
      }
      v <- validated()
      shiny::tagList(
        shiny::div(
          class = "text-muted small",
          if (length(active_auxiliaries()) == 0) {
            i18n$t("Estimation will run an intercept-only model (no auxiliaries).")
          } else {
            sprintf(i18n$t("Estimation will use auxiliaries: %s."), paste(active_auxiliaries(), collapse = ", "))
          }
        ),
        if (identical(v$aux_mode, "census")) {
          shiny::selectInput(
            ns("variance_method"), i18n$t("Variance-estimation method (advanced)"),
            choices = sae_estimation_config$standard_variance_methods,
            selected = sae_estimation_config$default_variance_method
          )
        },
        shiny::actionButton(ns("run"), i18n$t("Run estimation"), class = "btn-primary")
      )
    })

    result <- shiny::reactiveVal(NULL)

    shiny::observeEvent(input$run, {
      v <- validated()
      shiny::req(v, isTRUE(v$valid))
      v <- subset_validated(v, active_auxiliaries())

      method_key <- if (identical(v$aux_mode, "survey")) "fh_me" else "fh_standard"
      method <- get_estimation_method(method_key)

      shiny::withProgress(message = i18n$t("Fitting the model..."), value = 0, {
        progress_cb <- function(current, total) {
          shiny::incProgress(1 / total, detail = sprintf(i18n$t("Domain %d of %d"), current, total))
        }
        fit_result <- if (identical(method_key, "fh_me")) {
          method$fit(v, progress_callback = progress_cb)
        } else {
          vm <- if (is.null(input$variance_method)) sae_estimation_config$default_variance_method else input$variance_method
          method$fit(v, variance_method = vm, progress_callback = progress_cb)
        }
        result(fit_result)
      })
    })

    output$results <- shiny::renderUI({
      r <- result()
      if (is.null(r)) {
        return(shiny::div(class = "text-muted", i18n$t("No estimation has been run yet.")))
      }
      if (!r$converged) {
        return(shiny::div(class = "text-danger", format_issue(i18n, r$error)))
      }
      shiny::tagList(
        shiny::tagList(lapply(r$warnings, function(w) shiny::div(class = "text-warning", format_issue(i18n, w)))),
        shiny::div(
          class = "text-success",
          sprintf(
            i18n$t("Method: %s. Random-effect variance (sigma-u-squared): %.4g. %d in-sample domain(s), %d out-of-sample domain(s)."),
            i18n$t(get_estimation_method(r$method)$label_key), r$sigmau2, r$n_in_sample, r$n_out_of_sample
          )
        ),
        shiny::h5(i18n$t("Estimated coefficients"))
      )
    })

    output$coefficients_table <- shiny::renderTable({
      r <- result()
      shiny::req(r, r$converged)
      out <- r$coefficients
      names(out) <- c(i18n$t("Term"), i18n$t("Estimate"), i18n$t("Std. error"), i18n$t("t value"), i18n$t("p value"))
      out
    })

    output$estimates_preview <- shiny::renderTable({
      r <- result()
      shiny::req(r, r$converged)
      out <- utils::head(r$estimates, 10)
      names(out) <- c(
        i18n$t("Domain"), i18n$t("Direct estimate"), i18n$t("Direct MSE"), i18n$t("Direct CV"),
        i18n$t("Model estimate"), i18n$t("Model MSE"), i18n$t("Model CV"), i18n$t("Out-of-sample")
      )
      out
    })

    result
  })
}
