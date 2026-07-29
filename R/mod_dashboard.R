#' Translate a flagged-domains reason code into a plain-language sentence
#'
#' The single place mapping the internal `"flag_*"` codes returned by
#' [compute_flagged_domains()] to translated text -- used by the
#' flagged-domains panel and by every other view's tooltip/hover text that
#' needs to explain *why* a domain is drawn differently. Every branch is a
#' literal `i18n$t()` call (not a dynamic key lookup) so
#' `tools/check_translation_coverage.R`'s static walk can verify every
#' string actually exists in `inst/i18n/translations.json` -- the dynamic-
#' key pattern used for e.g. `mode_label_key` in `R/fct_report.R` is a
#' documented, narrow exception there, not the default for this codebase.
#'
#' @param code Character scalar, one of `compute_flagged_domains()`'s
#'   `"flag_*"` codes.
#' @param i18n A `shiny.i18n::Translator`.
#' @return Character scalar, translated.
dashboard_flag_reason_label <- function(code, i18n) {
  switch(code,
    flag_out_of_sample = i18n$t("Out-of-sample: this domain has no direct survey estimate; the value shown is a synthetic model prediction only, resting entirely on the auxiliary relationship."),
    flag_high_cv = i18n$t("High CV: the model estimate's CV exceeds the not-recommended-for-publication threshold."),
    flag_high_influence = i18n$t("High influence: this domain has an outsized effect on the fitted model (its Cook's-distance analog exceeds the configured threshold)."),
    flag_large_divergence = i18n$t("Large divergence: the direct and model estimates disagree by more than the configured threshold."),
    code
  )
}

#' Translate a quality-classification code (CLAUDE.md section A7.9)
#'
#' @param code Character scalar, one of `classify_quality()`'s
#'   `"quality_*"` codes.
#' @param i18n A `shiny.i18n::Translator`.
#' @return Character scalar, translated.
dashboard_quality_label <- function(code, i18n) {
  switch(code,
    quality_publishable = i18n$t("Publishable"),
    quality_caution = i18n$t("Publish with caution"),
    quality_not_recommended = i18n$t("Not recommended"),
    quality_unknown = i18n$t("Unknown"),
    code
  )
}

#' Dashboard module UI
#'
#' Renders the quality-check dashboard (CLAUDE.md section A8): the
#' flagged-domains panel (always visible, above every other view -- see
#' `mod_dashboard_server()`'s documentation for why it is not a tab a user
#' could fail to open), then a tabbed set of the estimates table, the
#' direct-versus-model scatter, the CV comparison, ranking stability, the
#' shrinkage plot, residual diagnostics, and the optional map.
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator` providing `t()` for translated text.
#' @return A `bslib::card` UI element.
mod_dashboard_ui <- function(id, i18n) {
  ns <- shiny::NS(id)
  shiny::div(
    id = ns("panel"),
    bslib::card(
      bslib::card_header(i18n$t("Quality-check dashboard")),
      bslib::card_body(
        shiny::uiOutput(ns("idle_message")),
        shiny::uiOutput(ns("flagged_panel")),
        shiny::uiOutput(ns("main"))
      )
    )
  )
}

#' Build the always-visible flagged-domains panel
#'
#' Not a tab, not behind a filter or a sort -- rendered directly in the
#' card body, above the tabbed views, so a user who never touches the
#' estimates table's sort/filter controls still sees every untrustworthy
#' domain and the specific reason it was flagged. CLAUDE.md section A8
#' requires this panel to "answer that question before the user thinks to
#' ask it"; a `bslib::card` tab satisfies "the flag is available" but not
#' "the flag cannot be missed", which is why this is deliberately plain,
#' unconditional UI rather than a `nav_panel()`.
#'
#' @param flagged Result of [compute_flagged_domains()].
#' @param i18n A `shiny.i18n::Translator`.
#' @param ns The module's namespace function (for element ids).
#' @return A `shiny::div()`.
dashboard_flagged_panel <- function(flagged, i18n, ns) {
  n_flagged <- sum(flagged$any_flag)

  if (n_flagged == 0) {
    return(shiny::div(
      id = ns("flagged_panel"), class = "alert alert-success",
      i18n$t("No domains are currently flagged as out-of-sample, high-CV, high-influence, or large-divergence.")
    ))
  }

  rows <- lapply(which(flagged$any_flag), function(i) {
    reason_text <- paste(
      vapply(flagged$reasons[[i]], dashboard_flag_reason_label, character(1), i18n = i18n),
      collapse = " "
    )
    shiny::tags$tr(
      shiny::tags$td(shiny::strong(flagged$domain_id[i])),
      shiny::tags$td(reason_text)
    )
  })

  shiny::div(
    id = ns("flagged_panel"), class = "alert alert-warning",
    shiny::tags$h4(class = "alert-heading", sprintf(
      i18n$t("%d domain(s) flagged: review before trusting these estimates"), n_flagged
    )),
    shiny::tags$table(
      class = "table table-sm mb-0",
      shiny::tags$thead(shiny::tags$tr(
        shiny::tags$th(i18n$t("Domain")), shiny::tags$th(i18n$t("Why it is flagged"))
      )),
      shiny::tags$tbody(rows)
    )
  )
}

#' 45-degree reference line's endpoints for a direct-versus-model plot
#' @keywords internal
dashboard_ref_line <- function(x, y) {
  lims <- range(c(x, y), na.rm = TRUE)
  list(x = lims, y = lims)
}

#' Dashboard module server
#'
#' Wires the Phase 3 estimation output, Phase 4 selection output, and
#' Phase 5 diagnostics into the interactive dashboard. `ready()` mirrors
#' `mod_diagnostics_server()`'s own readiness check (estimation converged);
#' the dashboard additionally requires `diagnosed()`, since every view here
#' -- including the flagged-domains panel -- reads from `run_diagnostics()`'s
#' output, not from the raw estimation result alone.
#'
#' @param id Character. Module namespace id.
#' @param i18n A `shiny.i18n::Translator`.
#' @param estimated Reactive as returned by [mod_estimate_server()].
#' @param diagnosed Reactive as returned by [mod_diagnostics_server()].
#' @return None.
mod_dashboard_server <- function(id, i18n, estimated, diagnosed) {
  shiny::moduleServer(id, function(input, output, session) {
    ns <- session$ns

    ready <- shiny::reactive({
      e <- estimated()
      d <- diagnosed()
      !is.null(e) && isTRUE(e$converged) && !is.null(d)
    })

    # Computed once per estimation run, not per output -- every view below
    # reads from this single reactive so the table, the plots, and the
    # flagged-domains panel can never disagree about which domains are
    # flagged. Wrapped in withProgress per CLAUDE.md section A12/Phase 3's
    # three-second rule: cheap in absolute terms, but this project treats
    # "no visible progress indicator" as a defect on principle for any
    # step downstream of estimation, not only the slow ones.
    dashboard_data <- shiny::reactive({
      shiny::req(ready())
      shiny::withProgress(message = i18n$t("Preparing dashboard..."), value = 0.5, {
        result <- estimated()
        diagnostics <- diagnosed()
        data <- list(
          result = result,
          diagnostics = diagnostics,
          table = build_estimates_table(result, diagnostics$quality),
          flagged = compute_flagged_domains(result, diagnostics),
          ranking = compute_ranking_stability(result),
          shrinkage = diagnostics$shrinkage_data
        )
        shiny::incProgress(0.5)
        data
      })
    })

    output$idle_message <- shiny::renderUI({
      if (ready()) return(NULL)
      shiny::div(
        id = ns("idle"), class = "text-muted",
        i18n$t("Complete estimation before viewing the dashboard.")
      )
    })

    output$flagged_panel <- shiny::renderUI({
      shiny::req(ready())
      dashboard_flagged_panel(dashboard_data()$flagged, i18n, ns)
    })

    output$main <- shiny::renderUI({
      shiny::req(ready())
      bslib::navset_card_tab(
        id = ns("views"),
        bslib::nav_panel(
          title = i18n$t("Estimates table"),
          shiny::downloadButton(ns("download_estimates"), i18n$t("Download table (CSV)"), class = "btn-sm mb-2 mt-2"),
          DT::DTOutput(ns("estimates_table"))
        ),
        bslib::nav_panel(title = i18n$t("Direct vs model"), plotly::plotlyOutput(ns("scatter_plot"), height = "520px")),
        bslib::nav_panel(title = i18n$t("CV comparison"), plotly::plotlyOutput(ns("cv_plot"), height = "520px")),
        bslib::nav_panel(title = i18n$t("Ranking stability"), plotly::plotlyOutput(ns("ranking_plot"), height = "520px")),
        bslib::nav_panel(title = i18n$t("Shrinkage"), plotly::plotlyOutput(ns("shrinkage_plot"), height = "520px")),
        bslib::nav_panel(
          title = i18n$t("Residual diagnostics"),
          plotly::plotlyOutput(ns("qq_plot"), height = "400px"),
          plotly::plotlyOutput(ns("resid_plot"), height = "400px")
        ),
        bslib::nav_panel(title = i18n$t("Map"), mod_dashboard_map_ui(ns, i18n))
      )
    })

    # ---- Estimates table (CLAUDE.md section A8, "Estimates table") --------

    output$estimates_table <- DT::renderDT({
      shiny::req(ready())
      t <- dashboard_data()$table
      f <- dashboard_data()$flagged
      any_flag <- f$any_flag[match(t$domain_id, f$domain_id)]

      display <- data.frame(
        domain_id = t$domain_id,
        direct_est = ifelse(is.na(t$direct_est), NA, round(t$direct_est, 3)),
        direct_cv = ifelse(is.na(t$direct_cv), NA, sprintf("%.1f%%", t$direct_cv * 100)),
        model_est = round(t$model_est, 3),
        model_cv = ifelse(is.na(t$model_cv), NA, sprintf("%.1f%%", t$model_cv * 100)),
        quality_class = vapply(t$quality_class, dashboard_quality_label, character(1), i18n = i18n),
        sample_status = ifelse(t$out_of_sample, i18n$t("Out-of-sample"), i18n$t("In-sample")),
        flagged = ifelse(any_flag, i18n$t("Flagged"), ""),
        stringsAsFactors = FALSE
      )
      names(display) <- c(
        i18n$t("Domain"), i18n$t("Direct estimate"), i18n$t("Direct CV"), i18n$t("Model estimate"),
        i18n$t("Model CV"), i18n$t("Quality"), i18n$t("Sample status"), i18n$t("Flag")
      )

      flag_col <- ncol(display)
      dt <- DT::datatable(
        display, rownames = FALSE, filter = "top",
        options = list(pageLength = 15, order = list(list(flag_col - 1, "desc"))),
        selection = "none"
      )
      DT::formatStyle(
        dt, columns = flag_col,
        target = "row",
        backgroundColor = DT::styleEqual(i18n$t("Flagged"), "#fff3cd")
      )
    })

    output$download_estimates <- shiny::downloadHandler(
      filename = function() "sae_estimates.csv",
      content = function(file) {
        t <- dashboard_data()$table
        f <- dashboard_data()$flagged
        export <- t
        export$any_flag <- f$any_flag[match(t$domain_id, f$domain_id)]
        export$reasons <- vapply(f$reasons[match(t$domain_id, f$domain_id)], paste, character(1), collapse = "; ")
        utils::write.csv(export, file, row.names = FALSE)
      }
    )

    # ---- Direct-versus-model scatter (CLAUDE.md section A8) ---------------

    output$scatter_plot <- plotly::renderPlotly({
      shiny::req(ready())
      t <- dashboard_data()$table
      f <- dashboard_data()$flagged
      shrink <- dashboard_data()$shrinkage
      d <- t[!t$out_of_sample, ]
      d$any_flag <- f$any_flag[match(d$domain_id, f$domain_id)]
      d$n_domain <- shrink$n_domain[match(d$domain_id, shrink$domain_id)]
      # point_size is a column on `d`, referenced by formula below rather
      # than passed as a raw pre-split vector -- `color = ~status_label`
      # splits `d` into one trace per level internally, and only values
      # plotly resolves via a `~column` formula against `data = d` are
      # correctly re-subset alongside that split; a same-length vector
      # computed outside the formula system would silently misalign once
      # split by colour group.
      d$point_size <- if (all(is.na(d$n_domain))) {
        rep(10, nrow(d))
      } else {
        scaled <- (d$n_domain - min(d$n_domain, na.rm = TRUE)) / max(1, diff(range(d$n_domain, na.rm = TRUE)))
        8 + 22 * ifelse(is.na(scaled), 0.3, scaled)
      }
      d$status_label <- ifelse(d$any_flag, i18n$t("Flagged"), i18n$t("Not flagged"))
      d$hover_text <- sprintf("%s<br>n = %s", d$domain_id, ifelse(is.na(d$n_domain), i18n$t("not available"), d$n_domain))
      ref <- dashboard_ref_line(d$model_est, d$direct_est)

      plotly::plot_ly() |>
        plotly::add_trace(
          data = d, x = ~model_est, y = ~direct_est, type = "scatter", mode = "markers",
          color = ~status_label, colors = c("#4682b4", "#d9534f"),
          marker = list(size = ~point_size, opacity = 0.75),
          text = ~hover_text, hoverinfo = "text"
        ) |>
        plotly::add_trace(
          x = ref$x, y = ref$y, type = "scatter", mode = "lines",
          line = list(color = "grey", dash = "dash"), showlegend = FALSE, hoverinfo = "none"
        ) |>
        plotly::layout(
          xaxis = list(title = i18n$t("Model estimate")), yaxis = list(title = i18n$t("Direct estimate")),
          legend = list(title = list(text = i18n$t("Status")))
        )
    })

    # ---- CV comparison (CLAUDE.md section A8) ------------------------------

    output$cv_plot <- plotly::renderPlotly({
      shiny::req(ready())
      ed <- dashboard_data()$diagnostics$efficiency_diagnostic
      f <- dashboard_data()$flagged
      d <- data.frame(
        domain_id = ed$domain_id, direct_cv = ed$direct_cv, model_cv = ed$model_cv,
        stringsAsFactors = FALSE
      )
      d$any_flag <- f$any_flag[match(d$domain_id, f$domain_id)]
      d$status_label <- ifelse(d$any_flag, i18n$t("Flagged"), i18n$t("Not flagged"))
      lims <- c(0, max(c(d$direct_cv, d$model_cv), na.rm = TRUE))

      plotly::plot_ly() |>
        plotly::add_trace(
          x = c(lims[1], lims[2], lims[1]), y = c(lims[1], lims[2], lims[2]),
          type = "scatter", mode = "none", fill = "toself",
          fillcolor = "rgba(70,150,70,0.12)", showlegend = FALSE, hoverinfo = "none"
        ) |>
        plotly::add_trace(
          data = d, x = ~direct_cv, y = ~model_cv, type = "scatter", mode = "markers",
          color = ~status_label, colors = c("#4682b4", "#d9534f"),
          text = ~domain_id, hoverinfo = "text"
        ) |>
        plotly::add_trace(
          x = lims, y = lims, type = "scatter", mode = "lines",
          line = list(color = "grey", dash = "dash"), showlegend = FALSE, hoverinfo = "none"
        ) |>
        plotly::layout(
          xaxis = list(title = i18n$t("Direct CV"), range = lims),
          yaxis = list(title = i18n$t("Model CV"), range = lims),
          legend = list(title = list(text = i18n$t("Status")))
        )
    })

    # ---- Ranking stability (CLAUDE.md section A8) --------------------------

    output$ranking_plot <- plotly::renderPlotly({
      shiny::req(ready())
      r <- dashboard_data()$ranking
      f <- dashboard_data()$flagged
      r$any_flag <- f$any_flag[match(r$domain_id, f$domain_id)]
      n <- nrow(r)

      # A single two-point line per domain, one trace per flag status
      # (not one trace per domain -- with up to 200+ domains, one trace
      # each is needlessly heavy for the browser). NA rows between
      # segments are the standard plotly trick for drawing many
      # disconnected line segments in a single trace. The domain id rides
      # along as hover text rather than a permanent on-chart label --
      # with 200+ domains, always-on text labels for every rank position
      # would be illegible; hover-to-identify (CLAUDE.md section A8's own
      # requirement for the scatter view) is used here too for the same
      # reason.
      make_segments <- function(sub) {
        n3 <- 3 * nrow(sub)
        list(
          x = as.vector(rbind(1, 2, NA))[seq_len(n3)],
          y = as.vector(rbind(sub$direct_rank, sub$model_rank, NA))[seq_len(n3)],
          text = as.vector(rbind(sub$domain_id, sub$domain_id, NA))[seq_len(n3)]
        )
      }
      normal <- r[!r$any_flag, ]
      flagged <- r[r$any_flag, ]
      seg_n <- make_segments(normal)
      seg_f <- make_segments(flagged)

      plotly::plot_ly() |>
        plotly::add_trace(
          x = seg_n$x, y = seg_n$y, type = "scatter", mode = "lines+markers",
          line = list(color = "#4682b4"), marker = list(color = "#4682b4", size = 5),
          name = i18n$t("Not flagged"), text = seg_n$text, hoverinfo = "text"
        ) |>
        plotly::add_trace(
          x = seg_f$x, y = seg_f$y, type = "scatter", mode = "lines+markers",
          line = list(color = "#d9534f"), marker = list(color = "#d9534f", size = 5),
          name = i18n$t("Flagged"), text = seg_f$text, hoverinfo = "text"
        ) |>
        plotly::layout(
          xaxis = list(
            tickmode = "array", tickvals = c(1, 2),
            ticktext = c(i18n$t("Direct ranking"), i18n$t("Model ranking")), range = c(0.5, 2.5)
          ),
          yaxis = list(title = i18n$t("Rank (1 = highest)"), autorange = "reversed"),
          showlegend = TRUE
        )
    })

    # ---- Shrinkage (CLAUDE.md sections A7.8/A8) ----------------------------

    output$shrinkage_plot <- plotly::renderPlotly({
      shiny::req(ready())
      s <- dashboard_data()$shrinkage
      f <- dashboard_data()$flagged
      if (all(is.na(s$n_domain))) {
        return(plotly::plotly_empty(type = "scatter", mode = "markers") |>
          plotly::layout(annotations = list(list(
            text = i18n$t("Sample size per domain was not provided, so this plot is not available."),
            showarrow = FALSE, font = list(size = 14)
          ))))
      }
      s$any_flag <- f$any_flag[match(s$domain_id, f$domain_id)]
      ref <- dashboard_ref_line(s$direct_est, s$model_est)
      # Precomputed plain vectors throughout, not plotly formulas (~) --
      # every value here feeds a *nested* marker.* property (color,
      # line.width), and plotly's tidy-evaluation of `~column` formulas is
      # only reliable for arguments plot_ly()/add_trace() recognise
      # directly at the top level (x, y, text, ...), not for plotly.js
      # marker properties set directly as in this "manual colour scale"
      # pattern.
      border_width <- ifelse(s$any_flag, 2, 0)

      plotly::plot_ly() |>
        plotly::add_trace(
          x = s$direct_est, y = s$model_est, type = "scatter", mode = "markers",
          text = sprintf("%s<br>n = %s", s$domain_id, s$n_domain), hoverinfo = "text",
          marker = list(
            size = 10, opacity = 0.8, color = s$n_domain, colorscale = "Viridis", showscale = TRUE,
            colorbar = list(title = i18n$t("Sample size (n)")),
            line = list(width = border_width, color = "#d9534f")
          )
        ) |>
        plotly::add_trace(
          x = ref$x, y = ref$y, type = "scatter", mode = "lines",
          line = list(color = "grey", dash = "dash"), showlegend = FALSE, hoverinfo = "none"
        ) |>
        plotly::layout(xaxis = list(title = i18n$t("Direct estimate")), yaxis = list(title = i18n$t("Model estimate")))
    })

    # ---- Residual diagnostics (CLAUDE.md sections A7.5/A8) -----------------

    output$qq_plot <- plotly::renderPlotly({
      shiny::req(ready())
      md <- dashboard_data()$diagnostics$model_diagnostics
      qq <- stats::qqnorm(md$stud_resid, plot.it = FALSE)
      probs <- c(0.25, 0.75)
      qy <- stats::quantile(md$stud_resid, probs, na.rm = TRUE, type = 7)
      qx <- stats::qnorm(probs)
      slope <- diff(qy) / diff(qx)
      intercept <- qy[1] - slope * qx[1]
      line_x <- range(qq$x)

      plotly::plot_ly() |>
        plotly::add_trace(
          x = qq$x, y = qq$y, type = "scatter", mode = "markers",
          marker = list(color = ifelse(md$domain_id %in% md$influential_domains, "#d9534f", "#4682b4")),
          text = md$domain_id, hoverinfo = "text", showlegend = FALSE
        ) |>
        plotly::add_trace(
          x = line_x, y = intercept + slope * line_x, type = "scatter", mode = "lines",
          line = list(color = "firebrick"), showlegend = FALSE, hoverinfo = "none"
        ) |>
        plotly::layout(
          title = i18n$t("Normal QQ plot: standardised residuals"),
          xaxis = list(title = i18n$t("Theoretical quantiles")), yaxis = list(title = i18n$t("Sample quantiles"))
        )
    })

    output$resid_plot <- plotly::renderPlotly({
      shiny::req(ready())
      md <- dashboard_data()$diagnostics$model_diagnostics
      influential <- md$domain_id %in% md$influential_domains

      plotly::plot_ly() |>
        plotly::add_trace(
          x = md$fitted, y = md$stud_resid, type = "scatter", mode = "markers",
          marker = list(color = ifelse(influential, "#d9534f", "#4682b4")),
          text = md$domain_id, hoverinfo = "text", showlegend = FALSE
        ) |>
        plotly::add_trace(
          x = range(md$fitted), y = c(0, 0), type = "scatter", mode = "lines",
          line = list(color = "grey", dash = "dash"), showlegend = FALSE, hoverinfo = "none"
        ) |>
        plotly::layout(
          title = i18n$t("Residuals against fitted values"),
          xaxis = list(title = i18n$t("Fitted value")), yaxis = list(title = i18n$t("Standardised residual"))
        )
    })

    mod_dashboard_map_server(input, output, session, ns, i18n, dashboard_data)

    invisible(NULL)
  })
}

#' The optional choropleth map's UI (CLAUDE.md section A8, "Optional map")
#'
#' **Ship decision (Phase 6), recorded here rather than only in
#' `docs/METHODS.md`, since it is the reason this map looks nothing like a
#' typical Shiny Leaflet map.** `leaflet`'s default basemap tiles are
#' fetched from a tile server over the network at render time; in a
#' training room with no connectivity -- this application's explicit
#' target environment, CLAUDE.md section A1 -- that produces blank grey
#' tiles under a set of estimate markers, a "looks fine in a connected dev
#' browser, silently degrades in the field" failure of exactly the kind
#' CLAUDE.md section A12/A3's Phase-3-style incidents warn about. Bundling
#' an offline tile cache was considered and rejected: it would add a
#' second, separate weight to the already-153MB bundle (CLAUDE.md section
#' A3) on top of the `sf`/`spdep` chain Phase 0 already verified runs under
#' Shinylive, for a feature (aerial/street basemap context) this
#' application's choropleths do not need -- an area's CV or estimate is
#' meaningful relative to its neighbours' shading, not to a street map
#' underneath it.
#'
#' The map ships, but drawn as a static choropleth with `sf`'s own
#' `plot.sf()` method rendered through the same `svglite`-to-inline-SVG
#' pipeline `R/fct_report.R` already uses for every other plot in this
#' application (`render_plot_svg()`/`svg_tag()`, reused here rather than
#' duplicated). This needs no new spatial dependency (`sf` is already
#' bundled transitively via `emdi`, confirmed in Phase 0), fetches nothing
#' over the network at render time, and degrades exactly as section A8
#' requires: gated behind a user-supplied boundary file, and its absence
#' leaves every other view fully functional. Boundary format is GeoJSON
#' only for v1 -- a single-file, self-contained format `sf::st_read()`
#' handles directly; zipped-shapefile upload is a straightforward but
#' non-trivial addition (multi-file upload handling) deferred to v1.1, not
#' silently dropped.
#'
#' @param ns The module's namespace function.
#' @param i18n A `shiny.i18n::Translator`.
#' @return A `shiny::div()`.
mod_dashboard_map_ui <- function(ns, i18n) {
  shiny::div(
    shiny::p(class = "text-muted", i18n$t("Optional: upload a boundary file (GeoJSON) to see a choropleth map of estimates or CVs by domain. This view is optional -- the rest of the dashboard works fully without it.")),
    shiny::fileInput(ns("boundary_file"), i18n$t("Boundary file (GeoJSON)"), accept = c(".geojson", ".json")),
    shiny::uiOutput(ns("map_controls")),
    shiny::uiOutput(ns("map_output"))
  )
}

#' Render a domain-level value as a static choropleth SVG
#'
#' Reuses `R/fct_report.R`'s `render_plot_svg()`/`svg_tag()` machinery --
#' see `mod_dashboard_map_ui()`'s documentation for why this is a static
#' `sf::plot()` rather than an interactive `leaflet` map. `sf`'s own
#' `plot.sf` S3 method is dispatched by base `graphics::plot()` once `sf`'s
#' namespace has been loaded (which `sf::st_read()` already does) -- `sf`
#' is never `library()`-attached, only called via `sf::`, per CLAUDE.md
#' section A11's "no `library()` of any package the app does not attach".
#'
#' @param merged_sf An `sf` object as returned by [join_map_data()].
#' @param value_col Character, the column in `merged_sf` to shade by.
#' @param title Character, translated plot title.
#' @return Character, SVG markup as returned by `render_plot_svg()`.
render_choropleth_svg <- function(merged_sf, value_col, title) {
  render_plot_svg(function() {
    graphics::plot(merged_sf[value_col], main = title, key.pos = 4, breaks = "quantile")
  }, width = 6, height = 6.5)
}

#' The optional choropleth map's server logic
#'
#' Not a `moduleServer()` of its own -- called from inside
#' `mod_dashboard_server()`'s `moduleServer()`, sharing its `input`/
#' `output`/`session`, so it reads the same `dashboard_data()` reactive as
#' every other view without a second copy of the estimation/diagnostics
#' pipeline.
#'
#' @param input,output,session The enclosing module's Shiny objects.
#' @param ns The enclosing module's namespace function.
#' @param i18n A `shiny.i18n::Translator`.
#' @param dashboard_data Reactive as built in [mod_dashboard_server()].
#' @return None (side effect: registers `output$map_controls`,
#'   `output$map_output`).
mod_dashboard_map_server <- function(input, output, session, ns, i18n, dashboard_data) {
  boundary_sf <- shiny::reactive({
    shiny::req(input$boundary_file)
    tryCatch(sf::st_read(input$boundary_file$datapath, quiet = TRUE), error = function(e) NULL)
  })

  output$map_controls <- shiny::renderUI({
    shiny::req(input$boundary_file)
    b <- boundary_sf()
    if (is.null(b)) {
      return(shiny::div(class = "text-danger", i18n$t("This file could not be read as a boundary file. Please upload a valid GeoJSON file.")))
    }
    geom_col <- attr(b, "sf_column")
    join_choices <- setdiff(names(b), geom_col)
    shiny::tagList(
      shiny::selectInput(ns("join_col"), i18n$t("Boundary column matching your domain id"), choices = join_choices),
      shiny::selectInput(
        ns("value_col"), i18n$t("Value to map"),
        choices = stats::setNames(c("model_est", "model_cv"), c(i18n$t("Model estimate"), i18n$t("Model CV")))
      )
    )
  })

  output$map_output <- shiny::renderUI({
    shiny::req(input$boundary_file, input$join_col, input$value_col)
    b <- boundary_sf()
    shiny::req(b)
    shiny::req(dashboard_data())

    merged <- tryCatch(join_map_data(b, input$join_col, dashboard_data()$table), error = function(e) NULL)
    if (is.null(merged)) {
      return(shiny::div(class = "text-danger", i18n$t("Could not join the boundary file to the dataset using the selected column.")))
    }
    if (sum(!is.na(merged[[input$value_col]])) == 0) {
      return(shiny::div(class = "text-warning", i18n$t("No domains in your dataset matched any area in the boundary file using the selected column.")))
    }

    value_label <- if (input$value_col == "model_est") i18n$t("Model estimate") else i18n$t("Model CV")
    svg <- tryCatch(render_choropleth_svg(merged, input$value_col, value_label), error = function(e) NULL)
    if (is.null(svg)) {
      return(shiny::div(class = "text-danger", i18n$t("The map could not be rendered from this boundary file.")))
    }
    svg_tag(svg)
  })

  invisible(NULL)
}
