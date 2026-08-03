#' Auxiliary selection module UI
#'
#' Renders the automatic auxiliary variable selection view per CLAUDE.md
#' section A6: criterion and search-strategy controls, force-include/
#' force-exclude, the inspectable selection-path table, the signal-to-noise
#' table (survey mode only), and the cross-mode contrast panel (survey
#' mode only).
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator` providing `t()` for translated text.
#' @return A `bslib::card` UI element.
mod_selection_ui <- function(id, i18n) {
  ns <- shiny::NS(id)
  shiny::div(
    id = ns("panel"),
    bslib::card(
      bslib::card_header(i18n$t("Auxiliary selection")),
      bslib::card_body(
        shiny::uiOutput(ns("controls")),
        shiny::uiOutput(ns("results")),
        shiny::tableOutput(ns("snr_table")),
        shiny::uiOutput(ns("contrast_panel")),
        shiny::h5(i18n$t("Selection path")),
        shiny::tableOutput(ns("path_table"))
      )
    )
  )
}

#' Auxiliary selection module server
#'
#' Runs [select_auxiliaries_with_contrast()] on demand -- never on its own
#' initiative -- against the validated data object, with force-include/
#' force-exclude and criterion/search choices taken from the UI, real
#' progress feedback (every candidate is a genuine model fit, so a search
#' over several auxiliaries can take several seconds under WebAssembly:
#' the Phase 3 amendment's three-second rule applies here as much as it
#' did to estimation itself), and translated rendering of every warning
#' and error via [format_issue()].
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator`.
#' @param validated Reactive as returned by [mod_validate_server()].
#' @param method Reactive as returned by [mod_method_server()] -- read here
#'   only for `correlation` (`aux_mode` is already carried on
#'   `validated()`), so this module can resolve the active method via
#'   [resolve_method_key()] (Phase S3, CLAUDE.md section A5.5 Invariant 2)
#'   exactly as `mod_estimate.R` does.
#' @param spatial Reactive as returned by [mod_spatial_server()]. Required
#'   (and must be `valid`) before selection can run when the resolved
#'   method is `"fh_spatial"`; ignored otherwise.
#' @return A reactive returning `NULL` until a selection has been run,
#'   otherwise a list with `primary`, `contrast`, `only_in_primary`,
#'   `only_in_other`, `diverges` -- the shape
#'   [select_auxiliaries_with_contrast()] returns for the census/survey
#'   axis, and the same shape built by hand (with `contrast = NULL`, no
#'   cross-mode contrast being meaningful for the spatial axis) when the
#'   resolved method is `"fh_spatial"`.
mod_selection_server <- function(id, i18n, validated, method, spatial) {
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
      r <- resolved()
      if (is.null(v) || !isTRUE(v$valid) || length(v$roles$auxiliaries) == 0) return(FALSE)
      if (is.null(r) || isTRUE(r$blocked)) return(FALSE)
      if (identical(r$method_key, "fh_spatial")) {
        sp <- spatial()
        if (is.null(sp) || !isTRUE(sp$valid)) return(FALSE)
      }
      TRUE
    })

    output$controls <- shiny::renderUI({
      v <- validated()
      r <- resolved()
      if (!is.null(v) && isTRUE(v$valid) && !is.null(r) && isTRUE(r$blocked)) {
        return(shiny::div(class = "text-danger", format_issue(i18n, r$issue)))
      }
      if (!ready()) {
        msg <- if (!is.null(v) && isTRUE(v$valid) && !is.null(r) &&
                     identical(r$method_key, "fh_spatial") && length(v$roles$auxiliaries) > 0) {
          i18n$t("The spatial model requires a validated spatial weights matrix. Supply spatial input (coordinates or a precomputed weights matrix) on the Spatial input tab before running the spatial model.")
        } else {
          i18n$t("Complete intake and validation (Upload, Column mapping, Method) with at least one auxiliary before running selection.")
        }
        return(shiny::div(class = "text-muted", msg))
      }
      v <- validated()
      auxiliaries <- v$roles$auxiliaries
      ceiling <- auxiliary_ceiling(v$n_in_sample)

      shiny::tagList(
        shiny::selectInput(
          ns("criterion"), i18n$t("Selection criterion"),
          choices = stats::setNames(
            sae_selection_config$criteria,
            vapply(sae_selection_config$criteria, function(k) i18n$t(criterion_label_key(k)), character(1))
          ),
          selected = sae_selection_config$default_criterion
        ),
        shiny::selectInput(
          ns("search"), i18n$t("Search strategy"),
          choices = stats::setNames(
            sae_selection_config$searches,
            vapply(sae_selection_config$searches, function(k) i18n$t(search_label_key(k)), character(1))
          ),
          selected = sae_selection_config$default_search
        ),
        shiny::selectizeInput(
          ns("force_include"), i18n$t("Force-include (never dropped)"),
          choices = auxiliaries, selected = character(0), multiple = TRUE
        ),
        shiny::selectizeInput(
          ns("force_exclude"), i18n$t("Force-exclude (never considered)"),
          choices = auxiliaries, selected = character(0), multiple = TRUE
        ),
        shiny::div(
          class = "text-muted small",
          sprintf(
            i18n$t("%d auxiliary/auxiliaries mapped; roughly %d in-sample domain(s) support up to about %d in a single model."),
            length(auxiliaries), v$n_in_sample, ceiling
          )
        ),
        shiny::actionButton(ns("run"), i18n$t("Run selection"), class = "btn-primary")
      )
    })

    result <- shiny::reactiveVal(NULL)

    shiny::observeEvent(input$run, {
      v <- validated()
      shiny::req(v, isTRUE(v$valid))
      r <- resolved()
      shiny::req(r, !isTRUE(r$blocked))

      shiny::withProgress(message = i18n$t("Running auxiliary selection..."), value = 0, {
        progress_cb <- function(current, total) {
          if (!is.null(total) && !is.na(total) && total > 0) {
            shiny::incProgress(1 / total, detail = sprintf(i18n$t("Fitting candidate model %d of %d..."), current, total))
          } else {
            shiny::incProgress(0, detail = sprintf(i18n$t("Fitting candidate model %d..."), current))
          }
        }
        # Spatial selection runs standalone via select_auxiliaries() directly
        # (never select_auxiliaries_with_contrast(), which is specific to the
        # census/survey axis) -- there is no meaningful spatial-vs-standard
        # cross-mode contrast to compute here, so `contrast` is always NULL,
        # wrapped in the same shape the rest of this module's rendering code
        # already expects.
        outcome <- if (identical(r$method_key, "fh_spatial")) {
          primary <- select_auxiliaries(
            v, "fh_spatial",
            criterion = input$criterion, search = input$search,
            force_include = input$force_include, force_exclude = input$force_exclude,
            progress_callback = progress_cb, spatial = spatial()
          )
          list(primary = primary, contrast = NULL, only_in_primary = character(0), only_in_other = character(0), diverges = FALSE)
        } else {
          select_auxiliaries_with_contrast(
            v,
            criterion = input$criterion, search = input$search,
            force_include = input$force_include, force_exclude = input$force_exclude,
            progress_callback = progress_cb
          )
        }
        result(outcome)
      })
    })

    output$results <- shiny::renderUI({
      r <- result()
      if (is.null(r)) {
        return(shiny::div(class = "text-muted", i18n$t("No selection has been run yet.")))
      }
      primary <- r$primary
      if (!primary$converged) {
        return(shiny::div(class = "text-danger", format_issue(i18n, primary$error)))
      }
      shiny::tagList(
        shiny::tagList(lapply(primary$warnings, function(w) shiny::div(class = "text-warning", format_issue(i18n, w)))),
        shiny::div(
          class = "text-success",
          if (length(primary$auxiliaries) == 0) {
            i18n$t("Selected model: intercept only (no auxiliaries).")
          } else {
            sprintf(i18n$t("Selected auxiliaries: %s."), paste(primary$auxiliaries, collapse = ", "))
          }
        )
      )
    })

    output$snr_table <- shiny::renderTable({
      r <- result()
      shiny::req(r, r$primary$converged, !is.null(r$primary$signal_to_noise))
      out <- r$primary$signal_to_noise
      names(out) <- c(
        i18n$t("Auxiliary"), i18n$t("Mean sampling variance"),
        i18n$t("Between-domain variance"), i18n$t("Signal-to-noise ratio")
      )
      out
    })

    output$contrast_panel <- shiny::renderUI({
      r <- result()
      shiny::req(r, r$primary$converged, !is.null(r$contrast))
      if (!r$contrast$converged) {
        return(shiny::div(
          class = "text-muted",
          i18n$t("The standard-mode comparison could not be computed for this data and settings.")
        ))
      }
      if (!r$diverges) {
        return(shiny::div(
          class = "text-muted",
          i18n$t("The measurement-error and standard-mode selections agree on the same auxiliaries here.")
        ))
      }
      shiny::div(
        class = "text-warning",
        shiny::p(i18n$t("The measurement-error and standard-mode selections disagree -- one of the most instructive contrasts in this model.")),
        if (length(r$only_in_primary) > 0) {
          shiny::p(sprintf(
            i18n$t("Selected under measurement-error mode but NOT under standard mode: %s."),
            paste(r$only_in_primary, collapse = ", ")
          ))
        },
        if (length(r$only_in_other) > 0) {
          shiny::p(sprintf(
            i18n$t("Selected under standard mode but NOT under measurement-error mode: %s. This is usually a sign that this auxiliary's own measurement error is large enough to outweigh its apparent predictive strength."),
            paste(r$only_in_other, collapse = ", ")
          ))
        }
      )
    })

    output$path_table <- shiny::renderTable({
      r <- result()
      shiny::req(r, r$primary$converged, !is.null(r$primary$path))
      out <- r$primary$path
      out$action <- vapply(out$action, function(a) i18n$t(action_label_key(a)), character(1))
      out$chosen <- ifelse(out$chosen, i18n$t("Yes"), i18n$t("No"))
      out$final <- ifelse(out$final, i18n$t("Yes"), i18n$t("No"))
      names(out) <- c(
        i18n$t("Step"), i18n$t("Action"), i18n$t("Variable"), i18n$t("Auxiliaries in model"),
        i18n$t("Criterion value"), i18n$t("Chosen this step"), i18n$t("Final model")
      )
      out
    })

    result
  })
}

#' Translation keys for each criterion, search strategy, and path action
#'
#' Kept as small pure lookup functions, separate from the reactive server
#' logic, so the UI's translated labels can never silently fall out of
#' step with [sae_selection_config]'s machine identifiers.
#' @keywords internal
criterion_label_key <- function(key) {
  switch(key,
    caic = "Conditional AIC (default)",
    aic = "AIC",
    bic = "BIC",
    kic = "KIC",
    adjr2 = "Adjusted R-squared",
    key
  )
}

#' @rdname criterion_label_key
search_label_key <- function(key) {
  switch(key,
    forward = "Forward (start empty, add one at a time)",
    backward = "Backward (start full, remove one at a time)",
    both = "Both directions (add or remove at each step)",
    exhaustive = "Exhaustive (every possible subset)",
    key
  )
}

#' @rdname criterion_label_key
action_label_key <- function(key) {
  switch(key,
    start = "Start",
    add = "Add",
    remove = "Remove",
    consider = "Consider",
    key
  )
}
