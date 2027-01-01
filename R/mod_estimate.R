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
#' Dispatches to the registered estimation method resolved by
#' [resolve_method_key()] from `validated()$aux_mode` (census/survey) and
#' `method()$correlation` (standard/spatial, Phase S3) -- CLAUDE.md section
#' A5.4's registry -- with real progress feedback for the fitting step
#' (mandatory per the Phase 1 amendment): every estimation and MSE
#' computation runs inside `shiny::withProgress()`, incremented per
#' jackknife replicate when the method reports one (see [fit_fh_me()]).
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator`.
#' @param validated Reactive as returned by [mod_validate_server()].
#' @param method Reactive as returned by [mod_method_server()] -- read here
#'   only for `correlation`, so the active method can be resolved via
#'   [resolve_method_key()] (Phase S3, CLAUDE.md section A5.5 Invariant 2),
#'   exactly as `mod_selection.R` does.
#' @param spatial Reactive as returned by [mod_spatial_server()]. Required
#'   (and must be `valid`) before estimation can run when the resolved
#'   method is `"fh_spatial"`; ignored otherwise.
#' @param selection Optional reactive as returned by
#'   [mod_selection_server()]. When it holds a converged selection result,
#'   estimation runs on `selection()$primary$auxiliaries` (the actively
#'   selected subset) rather than every originally mapped auxiliary; if
#'   selection has not been run yet (or its last run failed), estimation
#'   falls back to `validated()$roles$auxiliaries` unchanged, so this
#'   module remains fully usable on its own, exactly as in Phase 3.
#' @return A reactive returning `NULL` until an estimation has been run,
#'   otherwise the uniform result list documented at
#'   [build_estimation_result()] / [build_estimation_error()] /
#'   [build_spatial_estimation_result()].
mod_estimate_server <- function(id, i18n, validated, method, spatial, selection = NULL) {
  shiny::moduleServer(id, function(input, output, session) {
    ns <- session$ns

    resolved <- shiny::reactive({
      v <- validated()
      if (is.null(v) || !isTRUE(v$valid)) return(NULL)
      m <- method()
      resolve_method_key(v$aux_mode, if (is.null(m)) "no" else m$correlation)
    })

    ready <- shiny::reactive({
      v <- validated()
      if (is.null(v) || !isTRUE(v$valid)) return(FALSE)
      r <- resolved()
      if (is.null(r) || isTRUE(r$blocked)) return(FALSE)
      if (identical(r$method_key, "fh_spatial")) {
        sp <- spatial()
        if (is.null(sp) || !isTRUE(sp$valid)) return(FALSE)
      }
      TRUE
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
      v <- validated()
      r <- resolved()
      if (!is.null(v) && isTRUE(v$valid) && !is.null(r) && isTRUE(r$blocked)) {
        return(shiny::div(class = "text-danger", format_issue(i18n, r$issue)))
      }
      if (!ready()) {
        msg <- if (!is.null(v) && isTRUE(v$valid) && !is.null(r) && identical(r$method_key, "fh_spatial")) {
          i18n$t("The spatial model requires a validated spatial weights matrix. Supply spatial input (coordinates or a precomputed weights matrix) on the Spatial input tab before running the spatial model.")
        } else {
          i18n$t("Complete intake and validation (Upload, Column mapping, Method) before running estimation.")
        }
        return(shiny::div(class = "text-muted", msg))
      }
      shiny::tagList(
        shiny::div(
          class = "text-muted small",
          if (length(active_auxiliaries()) == 0) {
            i18n$t("Estimation will run an intercept-only model (no auxiliaries).")
          } else {
            sprintf(i18n$t("Estimation will use auxiliaries: %s."), paste(active_auxiliaries(), collapse = ", "))
          }
        ),
        if (identical(r$method_key, "fh_standard")) {
          shiny::selectInput(
            ns("variance_method"), i18n$t("Variance-estimation method (advanced)"),
            choices = sae_estimation_config$standard_variance_methods,
            selected = sae_estimation_config$default_variance_method
          )
        },
        if (identical(r$method_key, "fh_spatial")) {
          shiny::selectInput(
            ns("variance_method"), i18n$t("Variance-estimation method (advanced)"),
            choices = sae_estimation_config$spatial_variance_methods,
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
      r <- resolved()
      shiny::req(r, !isTRUE(r$blocked))
      v <- subset_validated(v, active_auxiliaries())

      method_key <- r$method_key
      registered <- get_estimation_method(method_key)

      shiny::withProgress(message = i18n$t("Fitting the model..."), value = 0, {
        progress_cb <- function(current, total) {
          shiny::incProgress(1 / total, detail = sprintf(i18n$t("Domain %d of %d"), current, total))
        }
        fit_result <- if (identical(method_key, "fh_me")) {
          registered$fit(v, progress_callback = progress_cb)
        } else if (identical(method_key, "fh_spatial")) {
          vm <- if (is.null(input$variance_method)) sae_estimation_config$default_variance_method else input$variance_method
          registered$fit(v, spatial = spatial(), variance_method = vm, progress_callback = progress_cb)
        } else {
          vm <- if (is.null(input$variance_method)) sae_estimation_config$default_variance_method else input$variance_method
          registered$fit(v, variance_method = vm, progress_callback = progress_cb)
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
      base_names <- c(
        i18n$t("Domain"), i18n$t("Direct estimate"), i18n$t("Direct MSE"), i18n$t("Direct CV"),
        i18n$t("Model estimate"), i18n$t("Model MSE"), i18n$t("Model CV"), i18n$t("Out-of-sample")
      )
      # The spatial result's estimates table (build_spatial_estimation_result(),
      # R/fct_fh_spatial.R) carries one extra column, has_mse, that neither the
      # standard nor ME result has (CLAUDE.md section A5.5 Invariant 1: an
      # out-of-sample spatial domain gets NO MSE at all, not merely an NA one
      # inferred from elsewhere) -- names(out) <- must match ncol(out) exactly
      # or this errors outright, so the extra column is named only when present.
      names(out) <- if ("has_mse" %in% names(out)) c(base_names, i18n$t("Has MSE (in-sample only)")) else base_names
      out
    })

    result
  })
}
