#' Spatial input module UI
#'
#' Optional spatial-extension input (CLAUDE.md section A5.5): lets the
#' user supply per-domain coordinates (to build a spatial weights matrix
#' `W` via `spdep`) or a precomputed weights matrix directly. This module
#' only builds and validates `W` -- no spatial estimation runs here; the
#' SEBLUP estimator itself is Phase S2 (`docs/SEBLUP-PLAN.md`), which
#' consumes this module's output.
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator` providing `t()` for translated text.
#' @return A `bslib::card` UI element.
mod_spatial_ui <- function(id, i18n) {
  ns <- shiny::NS(id)
  shiny::div(
    id = ns("panel"),
    bslib::card(
      bslib::card_header(i18n$t("Spatial input (optional)")),
      bslib::card_body(
        shiny::p(i18n$t("Optional: supply domain coordinates or a precomputed spatial weights matrix here to enable spatial modelling in a later step. Skip this if you do not need a spatial model.")),
        shiny::uiOutput(ns("body")),
        shiny::uiOutput(ns("morans_i"))
      )
    )
  )
}

#' Spatial input module server
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator`.
#' @param validated Reactive as returned by `mod_validate_server()` -- used
#'   to read the main dataset's `domain_id` values (in the main dataset's
#'   row order), which is the order the returned spatial weights matrix is
#'   aligned to, and (Phase S3) to compute the Moran's I diagnostic panel
#'   once `W` is valid ([compute_spatial_diagnostics()],
#'   `R/utils_spatial.R`). This module does not otherwise depend on the
#'   main intake pipeline's mode or auxiliary choices.
#' @return A reactive returning `NULL` until the spatial input is complete
#'   enough to attempt validation, otherwise the list returned by
#'   [validate_spatial_input()] (`errors`, `warnings`, `valid`, and, when
#'   valid, `W`/`w_domain_ids`). As a side effect, once valid, also renders
#'   the Moran's I spatial-autocorrelation diagnostic (on the direct
#'   estimates and on OLS regression residuals) so a user can justify
#'   choosing the spatial model rather than assume it.
mod_spatial_server <- function(id, i18n, validated) {
  shiny::moduleServer(id, function(input, output, session) {
    ns <- session$ns

    coord_parsed <- shiny::reactive({
      if (is.null(input$coord_file)) return(NULL)
      parse_csv(input$coord_file$datapath)
    })

    w_parsed <- shiny::reactive({
      if (is.null(input$w_file)) return(NULL)
      read_precomputed_weights_csv(input$w_file$datapath)
    })

    output$body <- shiny::renderUI({
      v <- validated()
      if (is.null(v) || !isTRUE(v$valid)) {
        return(shiny::div(
          class = "text-muted",
          i18n$t("Complete intake and validation (Upload, Column mapping, Method) before supplying spatial input.")
        ))
      }
      shiny::tagList(
        shiny::radioButtons(
          ns("input_kind"), i18n$t("How will you supply the spatial structure?"),
          choices = stats::setNames(
            c("coordinates", "precomputed_w"),
            c(
              i18n$t("Domain coordinates (the app will build the weights matrix for you)"),
              i18n$t("A precomputed spatial weights matrix")
            )
          ),
          selected = "coordinates"
        ),
        shiny::uiOutput(ns("kind_ui"))
      )
    })

    output$kind_ui <- shiny::renderUI({
      shiny::req(input$input_kind)
      if (identical(input$input_kind, "precomputed_w")) {
        shiny::tagList(
          shiny::fileInput(ns("w_file"), i18n$t("Weights matrix file (CSV)"), accept = c(".csv")),
          shiny::uiOutput(ns("feedback"))
        )
      } else {
        shiny::tagList(
          shiny::fileInput(ns("coord_file"), i18n$t("Coordinates file (CSV)"), accept = c(".csv")),
          shiny::uiOutput(ns("coord_mapping_ui")),
          shiny::selectInput(
            ns("method"), i18n$t("Neighbour method"),
            choices = stats::setNames(
              c("knn", "band"),
              c(i18n$t("k-nearest neighbours"), i18n$t("Distance band"))
            )
          ),
          shiny::uiOutput(ns("method_param_ui")),
          shiny::uiOutput(ns("feedback"))
        )
      }
    })

    output$coord_mapping_ui <- shiny::renderUI({
      p <- coord_parsed()
      shiny::req(p)
      shiny::req(isTRUE(p$ok))
      cols <- names(p$data)
      guesses <- guess_spatial_roles(cols)
      sel <- function(x) if (is.na(x)) "" else x
      shiny::tagList(
        shiny::selectInput(ns("coord_domain_id"), i18n$t("Domain identifier column"), choices = c("", cols), selected = sel(guesses$domain_id)),
        shiny::selectInput(ns("coord_longitude"), i18n$t("Longitude column"), choices = c("", cols), selected = sel(guesses$longitude)),
        shiny::selectInput(ns("coord_latitude"), i18n$t("Latitude column"), choices = c("", cols), selected = sel(guesses$latitude)),
        shiny::selectInput(ns("coord_quality"), i18n$t("Coordinate-quality flag column (optional)"), choices = c("", cols), selected = sel(guesses$quality))
      )
    })

    output$method_param_ui <- shiny::renderUI({
      shiny::req(input$method)
      if (identical(input$method, "band")) {
        shiny::numericInput(ns("distance_km"), i18n$t("Neighbour distance band (km)"), value = 50, min = 1)
      } else {
        shiny::numericInput(ns("k"), i18n$t("Number of nearest neighbours (k)"), value = sae_spatial_config$default_k, min = 1)
      }
    })

    result <- shiny::reactive({
      v <- validated()
      shiny::req(v)
      shiny::req(isTRUE(v$valid))
      domain_ids <- as.character(v$data[[v$roles$domain_id]])

      if (identical(input$input_kind, "precomputed_w")) {
        wp <- w_parsed()
        shiny::req(wp)
        if (!isTRUE(wp$ok)) {
          return(list(
            errors = list(list(rule = "spatial_w_unreadable", severity = "error", key = wp$key, params = wp$params)),
            warnings = list(), valid = FALSE, W = NULL, w_domain_ids = NULL
          ))
        }
        validate_spatial_input(domain_ids, precomputed_w = wp$W)
      } else {
        p <- coord_parsed()
        shiny::req(p)
        shiny::req(isTRUE(p$ok))
        shiny::req(input$coord_domain_id, input$coord_longitude, input$coord_latitude)
        shiny::req(nzchar(input$coord_domain_id), nzchar(input$coord_longitude), nzchar(input$coord_latitude))

        cd <- p$data
        idx <- match(domain_ids, as.character(cd[[input$coord_domain_id]]))
        lon <- suppressWarnings(as.numeric(as.character(cd[[input$coord_longitude]][idx])))
        lat <- suppressWarnings(as.numeric(as.character(cd[[input$coord_latitude]][idx])))

        quality <- NULL
        if (!is.null(input$coord_quality) && nzchar(input$coord_quality)) {
          qraw <- as.character(cd[[input$coord_quality]][idx])
          quality <- tolower(trimws(qraw)) %in% c("true", "1", "yes", "oui", "vrai")
        }

        method <- if (is.null(input$method)) sae_spatial_config$default_method else input$method
        k_val <- if (identical(method, "band")) sae_spatial_config$default_k else (if (is.null(input$k)) sae_spatial_config$default_k else input$k)
        dist_val <- if (identical(method, "band")) (if (is.null(input$distance_km)) 50 else input$distance_km) else NULL

        validate_spatial_input(
          domain_ids, longitude = lon, latitude = lat, low_quality_flag = quality,
          method = method, k = k_val, distance_km = dist_val
        )
      }
    })

    # The Moran's I diagnostic (Phase S3, CLAUDE.md section A5.5): lets a
    # user JUSTIFY choosing the spatial model on their own data rather than
    # assume it because the auxiliaries happen to come from a census.
    # Deliberately computed as soon as W is valid, not gated on estimation
    # having been run -- see compute_spatial_diagnostics()'s own
    # documentation (R/utils_spatial.R) for why its residual test uses a
    # self-contained OLS fit rather than requiring a Fay-Herriot model.
    output$morans_i <- shiny::renderUI({
      v <- validated()
      r <- result()
      shiny::req(v, isTRUE(v$valid), r, isTRUE(r$valid))

      diag <- tryCatch(compute_spatial_diagnostics(v, r), error = function(e) e)
      if (inherits(diag, "error")) {
        return(shiny::div(
          class = "text-warning",
          sprintf(i18n$t("Moran's I could not be computed: %s"), conditionMessage(diag))
        ))
      }

      direct_interp <- interpret_morans_i(diag$direct)
      resid_interp <- if (!is.null(diag$residual)) interpret_morans_i(diag$residual) else NULL

      shiny::tagList(
        shiny::h5(i18n$t("Spatial autocorrelation diagnostic (Moran's I)")),
        shiny::p(i18n$t("Moran's I tests whether domains that are close to each other tend to have more similar values than distant domains do -- the evidence that justifies choosing a spatial model, rather than assuming spatial correlation is present.")),
        shiny::p(shiny::strong(i18n$t("Direct estimates:")), " ", format_issue(i18n, direct_interp)),
        if (!is.null(resid_interp)) {
          shiny::p(
            shiny::strong(i18n$t("Regression residuals (after accounting for the mapped auxiliaries):")),
            " ", format_issue(i18n, resid_interp)
          )
        } else {
          shiny::p(class = "text-muted", i18n$t("The regression-residual Moran's I could not be computed for this data (too few in-sample domains relative to the mapped auxiliaries)."))
        }
      )
    })

    output$feedback <- shiny::renderUI({
      r <- result()
      shiny::req(r)
      shiny::tagList(
        if (length(r$errors) > 0) {
          shiny::tagList(
            shiny::h5(class = "text-danger", sprintf(i18n$t("%d error(s) found. Fix these before proceeding:"), length(r$errors))),
            shiny::tags$ul(lapply(r$errors, function(e) shiny::tags$li(format_issue(i18n, e))))
          )
        },
        if (length(r$warnings) > 0) {
          shiny::tagList(
            shiny::h5(class = "text-warning", sprintf(i18n$t("%d warning(s):"), length(r$warnings))),
            shiny::tags$ul(lapply(r$warnings, function(w) shiny::tags$li(format_issue(i18n, w))))
          )
        },
        if (isTRUE(r$valid)) {
          shiny::div(
            class = "text-success",
            sprintf(i18n$t("Spatial weights matrix built: %d domain(s), row-standardised."), length(r$w_domain_ids))
          )
        }
      )
    })

    result
  })
}
