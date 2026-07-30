#' Render a base-R plot to inline, self-contained SVG markup
#'
#' The report is a self-contained HTML document (CLAUDE.md section A7): no
#' Pandoc/Quarto at runtime (see A7's own note on why, added in Phase 5),
#' and no external image files or network references either. Renders
#' ordinary base-R graphics to a temporary SVG file via `svglite::svglite()`,
#' then reads the markup back and strips the XML/DOCTYPE preamble so the
#' `<svg>` element can be embedded directly inline in the HTML body.
#'
#' **Why `svglite`, not base R's own `grDevices::svg()`.** Tried first,
#' since it needs no new dependency: `grDevices::svg()` (Cairo-backed)
#' encodes every character as a `<use xlink:href="#glyph-N-M">` reference
#' into a `<defs>` glyph-outline table, with each glyph's x-position
#' computed once at render time. Verified empirically during Phase 5
#' development that this renders with visibly corrupted, overlapping text
#' in a real browser (confirmed by direct visual inspection, not merely
#' inferred) -- axis labels and titles came out as garbled character soup.
#' Neither an explicit `family` argument nor any other `svg()` parameter
#' changed this. `svglite` (a small, focused, actively-maintained CRAN
#' package purpose-built for portable web SVG output) instead emits real
#' `<text>` elements containing the literal label strings -- confirmed by
#' directly inspecting the emitted markup and by rendering it in a browser,
#' both showing clean, correctly-spaced text. It is declared in
#' `tools/ci_dependencies.R` for exactly this reason: a package genuinely
#' used by the app must be declared and provisioned in CI, never left to
#' work only because it happened to already be installed locally (the
#' Phase 3 `emdi` lesson, see `docs/DEVELOPMENT.md`).
#'
#' Verified empirically that the resulting markup contains no external
#' references regardless of device: every `xlink:href`/`href` it emits is
#' a same-document fragment reference, never a URL.
#'
#' @param plot_fn A zero-argument function that calls base graphics
#'   functions (`plot()`, `points()`, `abline()`, ...) to draw one plot.
#' @param width,height Numeric, inches, passed to `svglite::svglite()`.
#' @return Character scalar: the `<svg>...</svg>` markup, starting at `<svg`.
render_plot_svg <- function(plot_fn, width = 6, height = 4) {
  # svglite's text rendering goes through systemfonts, which -- for the
  # font-matching/glyph-shaping path svglite actually exercises here --
  # hard-requires 'textshaping' (loadNamespace(), not requireNamespace(),
  # so it errors rather than degrading). Under WASM, textshaping is
  # available in the r-wasm package repo but was never being bundled,
  # because nothing in this codebase calls it by name, so shinylive's
  # static dependency scan never found it -- textshaping is only a
  # Suggests of systemfonts, not a hard Imports/Depends shinylive's export
  # walks automatically. This was invisible against native R (Gate 1's own
  # target build), where textshaping happened to already be installed,
  # exactly the Phase 3 emdi/docs/DEVELOPMENT.md gap: a genuine runtime
  # dependency that only surfaces when tested against the actual shipped
  # build. The line below is a real (if inert) reference that makes it
  # visible to that static scan; see tools/ci_dependencies.R for the
  # matching CI/export-time install declaration.
  requireNamespace("textshaping", quietly = TRUE)
  tmp <- tempfile(fileext = ".svg")
  svglite::svglite(tmp, width = width, height = height)
  tryCatch(plot_fn(), finally = grDevices::dev.off())
  svg_text <- paste(readLines(tmp, warn = FALSE), collapse = "\n")
  unlink(tmp)
  sub("^.*?(<svg)", "\\1", svg_text)
}

#' Wrap rendered SVG markup for embedding in a `shiny`/`htmltools` tag tree
#'
#' @param svg_text Character, as returned by [render_plot_svg()].
#' @return A `shiny::HTML()` object (marked as already-safe raw markup, so
#'   it is not re-escaped when the surrounding tag tree is serialised).
svg_tag <- function(svg_text) {
  shiny::div(class = "report-plot", shiny::HTML(svg_text))
}

#' Format a number for report display, or a translated "not available"
#'
#' @param x Numeric scalar (may be `NA`).
#' @param i18n A `shiny.i18n::Translator`.
#' @param digits Integer, significant digits for `%.<digits>g`-style display.
#' @param percent Logical: display as a percentage (`x * 100`, with `%`).
#' @return Character scalar.
fmt_num <- function(x, i18n, digits = 4, percent = FALSE) {
  if (is.null(x) || length(x) == 0 || is.na(x)) return(i18n$t("not available"))
  if (percent) return(sprintf("%.1f%%", x * 100))
  sprintf(paste0("%.", digits, "g"), x)
}

#' The bias-diagnostic scatter: direct estimates against model estimates
#'
#' The 45-degree line represents perfect agreement; CLAUDE.md section A7.6
#' requires it alongside the scatter.
#' @keywords internal
plot_bias_scatter <- function(bias_diagnostic, i18n) {
  render_plot_svg(function() {
    direct <- bias_diagnostic$direct
    model_est <- bias_diagnostic$model_est
    lims <- range(c(direct, model_est), na.rm = TRUE)
    graphics::plot(
      model_est, direct, xlim = lims, ylim = lims, pch = 16, col = grDevices::adjustcolor("steelblue", 0.7),
      xlab = i18n$t("Model estimate"), ylab = i18n$t("Direct estimate"), main = i18n$t("Direct versus model estimates")
    )
    graphics::abline(a = 0, b = 1, col = "grey40", lty = 2)
    graphics::abline(a = bias_diagnostic$intercept, b = bias_diagnostic$slope, col = "firebrick")
    graphics::legend(
      "topleft", legend = c(i18n$t("45-degree line"), i18n$t("Fitted regression line")),
      col = c("grey40", "firebrick"), lty = c(2, 1), bty = "n", cex = 0.8
    )
  }, width = 5.5, height = 5)
}

#' A normal QQ plot for a vector of standardised values
#' @keywords internal
plot_qq <- function(values, i18n, title) {
  render_plot_svg(function() {
    stats::qqnorm(values, main = title, xlab = i18n$t("Theoretical quantiles"), ylab = i18n$t("Sample quantiles"), pch = 16, col = grDevices::adjustcolor("steelblue", 0.7))
    stats::qqline(values, col = "firebrick")
  }, width = 5, height = 4.5)
}

#' Standardised residuals against fitted values
#' @keywords internal
plot_residuals_vs_fitted <- function(model_diagnostics, i18n) {
  render_plot_svg(function() {
    graphics::plot(
      model_diagnostics$fitted, model_diagnostics$stud_resid, pch = 16, col = grDevices::adjustcolor("steelblue", 0.7),
      xlab = i18n$t("Fitted value"), ylab = i18n$t("Standardised residual"), main = i18n$t("Residuals against fitted values")
    )
    graphics::abline(h = 0, col = "grey40", lty = 2)
  }, width = 5.5, height = 4.5)
}

#' CV comparison: direct CV against model CV, with the improvement region
#' shaded (CLAUDE.md section A8 describes the same view for the dashboard;
#' reused here as a static plot for the report).
#' @keywords internal
plot_cv_comparison <- function(efficiency_diagnostic, i18n) {
  render_plot_svg(function() {
    direct_cv <- efficiency_diagnostic$direct_cv
    model_cv <- efficiency_diagnostic$model_cv
    lims <- c(0, max(c(direct_cv, model_cv), na.rm = TRUE))
    graphics::plot(
      direct_cv, model_cv, xlim = lims, ylim = lims, pch = 16, col = grDevices::adjustcolor("steelblue", 0.7),
      xlab = i18n$t("Direct CV"), ylab = i18n$t("Model CV"), main = i18n$t("CV comparison: direct versus model")
    )
    graphics::polygon(
      x = c(lims[1], lims[2], lims[1]), y = c(lims[1], lims[2], lims[2]),
      col = grDevices::adjustcolor("forestgreen", 0.08), border = NA
    )
    graphics::abline(a = 0, b = 1, col = "grey40", lty = 2)
  }, width = 5, height = 5)
}

#' Shrinkage behaviour: model versus direct estimates, coloured by sample size
#' @keywords internal
plot_shrinkage <- function(shrinkage_data, i18n) {
  if (all(is.na(shrinkage_data$n_domain))) return(NULL)
  render_plot_svg(function() {
    n <- shrinkage_data$n_domain
    pal <- grDevices::colorRampPalette(c("firebrick", "steelblue"))(100)
    rank_n <- as.integer(cut(n, breaks = 100, include.lowest = TRUE))
    lims <- range(c(shrinkage_data$direct_est, shrinkage_data$model_est), na.rm = TRUE)
    graphics::plot(
      shrinkage_data$direct_est, shrinkage_data$model_est, xlim = lims, ylim = lims,
      pch = 16, col = pal[rank_n],
      xlab = i18n$t("Direct estimate"), ylab = i18n$t("Model estimate"), main = i18n$t("Shrinkage by domain sample size")
    )
    graphics::abline(a = 0, b = 1, col = "grey40", lty = 2)
    graphics::legend(
      "topleft", legend = c(i18n$t("Smaller n"), i18n$t("Larger n")),
      col = c("firebrick", "steelblue"), pch = 16, bty = "n", cex = 0.8
    )
  }, width = 5.5, height = 5)
}

#' The report verdict section
#'
#' The single most important section this file renders: an explicit,
#' translated, plain-language statement of whether the model can be
#' trusted, built directly from [compute_report_verdict()]'s result.
#' Never conditionally omitted -- a passing model gets a positive
#' confirmation, not silence, so its position (see [report_section_order()])
#' is meaningful either way.
#' @keywords internal
report_section_verdict <- function(diagnostics, i18n) {
  v <- diagnostics$verdict
  bd <- diagnostics$bias_diagnostic
  ed <- diagnostics$efficiency_diagnostic

  if (!v$leads_with_failure) {
    return(shiny::div(
      id = "section-verdict", class = "report-section verdict-pass",
      shiny::h2(i18n$t("Model quality: passes both checks")),
      shiny::p(sprintf(
        i18n$t("The bias diagnostic and the efficiency diagnostic both pass: the model shows no material bias against the direct estimates, and reduces the median CV by %s relative to direct estimation."),
        fmt_num(ed$median_cv_reduction, i18n, percent = TRUE)
      ))
    ))
  }

  reasons <- shiny::tags$ul(
    if (v$bias_fails) shiny::tags$li(sprintf(
      i18n$t("The bias diagnostic failed: regressing direct estimates on model estimates gives a slope of %s (versus the ideal of 1) and an intercept of %s (versus the ideal of 0), a difference too large to attribute to chance alone."),
      fmt_num(bd$slope, i18n), fmt_num(bd$intercept, i18n)
    )),
    if (v$efficiency_negligible) shiny::tags$li(sprintf(
      i18n$t("The efficiency gain over direct estimation is negligible: the median CV reduction across in-sample domains is only %s."),
      fmt_num(ed$median_cv_reduction, i18n, percent = TRUE)
    ))
  )

  shiny::div(
    id = "section-verdict", class = "report-section verdict-fail",
    shiny::h2(i18n$t("Model quality: do not trust this model without further work")),
    shiny::p(shiny::strong(i18n$t("This finding is placed first, before any other section, because a technically correct set of numbers presented with the same confident formatting as a sound model would be misleading."))),
    reasons,
    shiny::p(i18n$t("The detailed diagnostics below explain these findings; every number in this report remains accurate, but none of it should be read as evidence that this model is fit for publication or policy use as it stands."))
  )
}

#' Run metadata (CLAUDE.md section A7.1)
#' @keywords internal
report_section_metadata <- function(meta, i18n) {
  shiny::div(
    id = "section-metadata", class = "report-section",
    shiny::h2(i18n$t("Run information")),
    shiny::tags$table(
      shiny::tags$tr(shiny::tags$th(i18n$t("File")), shiny::tags$td(meta$file_name %||% i18n$t("not available"))),
      shiny::tags$tr(shiny::tags$th(i18n$t("File hash (MD5)")), shiny::tags$td(meta$file_hash %||% i18n$t("not available"))),
      shiny::tags$tr(shiny::tags$th(i18n$t("Rows")), shiny::tags$td(meta$row_count %||% i18n$t("not available"))),
      shiny::tags$tr(shiny::tags$th(i18n$t("Mode")), shiny::tags$td(i18n$t(meta$mode_label_key %||% "not available"))),
      shiny::tags$tr(shiny::tags$th(i18n$t("Run date")), shiny::tags$td(meta$run_date %||% i18n$t("not available"))),
      shiny::tags$tr(shiny::tags$th(i18n$t("Application version")), shiny::tags$td(meta$app_version %||% i18n$t("not available")))
    )
  )
}

#' Data summary (CLAUDE.md section A7.2)
#' @keywords internal
report_section_data_summary <- function(diagnostics, i18n) {
  s <- diagnostics$data_summary
  shiny::div(
    id = "section-data-summary", class = "report-section",
    shiny::h2(i18n$t("Data summary")),
    shiny::p(sprintf(
      i18n$t("%d in-sample domain(s), %d out-of-sample domain(s), %d row(s) total."),
      s$n_in_sample, s$n_out_of_sample, s$n_rows
    )),
    shiny::tags$table(
      shiny::tags$tr(shiny::tags$th(""), shiny::tags$th(i18n$t("Direct estimate")), shiny::tags$th(i18n$t("Direct CV"))),
      shiny::tags$tr(shiny::tags$td(i18n$t("Minimum")), shiny::tags$td(fmt_num(s$direct_est_summary$min, i18n)), shiny::tags$td(fmt_num(s$direct_cv_summary$min, i18n, percent = TRUE))),
      shiny::tags$tr(shiny::tags$td(i18n$t("Median")), shiny::tags$td(fmt_num(s$direct_est_summary$median, i18n)), shiny::tags$td(fmt_num(s$direct_cv_summary$median, i18n, percent = TRUE))),
      shiny::tags$tr(shiny::tags$td(i18n$t("Mean")), shiny::tags$td(fmt_num(s$direct_est_summary$mean, i18n)), shiny::tags$td(fmt_num(s$direct_cv_summary$mean, i18n, percent = TRUE))),
      shiny::tags$tr(shiny::tags$td(i18n$t("Maximum")), shiny::tags$td(fmt_num(s$direct_est_summary$max, i18n)), shiny::tags$td(fmt_num(s$direct_cv_summary$max, i18n, percent = TRUE)))
    )
  )
}

#' The selection path (CLAUDE.md section A7.3), if selection was run
#' @keywords internal
report_section_selection_path <- function(selection, i18n) {
  if (is.null(selection) || !isTRUE(selection$primary$converged)) return(NULL)
  primary <- selection$primary
  path <- primary$path

  rows <- lapply(seq_len(nrow(path)), function(i) {
    shiny::tags$tr(
      shiny::tags$td(path$step[i]), shiny::tags$td(path$action[i]),
      shiny::tags$td(if (is.na(path$variable[i])) "" else path$variable[i]),
      shiny::tags$td(path$auxiliaries[i]),
      shiny::tags$td(fmt_num(path$criterion[i], i18n)),
      shiny::tags$td(if (isTRUE(path$final[i])) shiny::tags$strong(i18n$t("Final")) else "")
    )
  })

  shiny::div(
    id = "section-selection-path", class = "report-section",
    shiny::h2(i18n$t("Selection path")),
    shiny::p(sprintf(
      i18n$t("Search strategy: %s. Criterion: %s. Selected auxiliaries: %s."),
      primary$search, primary$criterion,
      if (length(primary$auxiliaries) == 0) i18n$t("none (intercept only)") else paste(primary$auxiliaries, collapse = ", ")
    )),
    shiny::tags$table(
      shiny::tags$tr(
        shiny::tags$th(i18n$t("Step")), shiny::tags$th(i18n$t("Action")), shiny::tags$th(i18n$t("Variable")),
        shiny::tags$th(i18n$t("Auxiliaries in model")), shiny::tags$th(i18n$t("Criterion value")), shiny::tags$th("")
      ),
      rows
    )
  )
}

#' Model output (CLAUDE.md section A7.4)
#' @keywords internal
report_section_model_output <- function(diagnostics, i18n) {
  mo <- diagnostics$model_output
  coef_rows <- lapply(seq_len(nrow(mo$coefficients)), function(i) {
    row <- mo$coefficients[i, ]
    shiny::tags$tr(
      shiny::tags$td(row$term), shiny::tags$td(fmt_num(row$estimate, i18n)), shiny::tags$td(fmt_num(row$std_error, i18n)),
      shiny::tags$td(fmt_num(row$t_value, i18n)), shiny::tags$td(fmt_num(row$p_value, i18n, digits = 3))
    )
  })
  shiny::div(
    id = "section-model-output", class = "report-section",
    shiny::h2(i18n$t("Model output")),
    if (isTRUE(mo$collapsed)) shiny::p(class = "text-warning", i18n$t("The estimated random-effect variance is at or near zero: the model has collapsed to a synthetic regression estimator.")),
    shiny::tags$table(
      shiny::tags$tr(shiny::tags$th(i18n$t("Term")), shiny::tags$th(i18n$t("Estimate")), shiny::tags$th(i18n$t("Std. error")), shiny::tags$th(i18n$t("t value")), shiny::tags$th(i18n$t("p value"))),
      coef_rows
    ),
    shiny::p(sprintf(
      i18n$t("Random-effect variance (sigma-u-squared): %s. FH R-squared: %s. Adjusted R-squared: %s."),
      fmt_num(mo$sigmau2, i18n), fmt_num(mo$fh_r2, i18n), fmt_num(mo$adj_r2, i18n)
    ))
  )
}

#' Model diagnostics (CLAUDE.md section A7.5)
#' @keywords internal
report_section_model_diagnostics <- function(diagnostics, i18n) {
  md <- diagnostics$model_diagnostics
  qq_svg <- plot_qq(md$stud_resid, i18n, i18n$t("Normal QQ plot: standardised residuals"))
  resid_svg <- plot_residuals_vs_fitted(md, i18n)

  shiny::div(
    id = "section-model-diagnostics", class = "report-section",
    shiny::h2(i18n$t("Model diagnostics")),
    shiny::p(i18n$t("The standardised residual and the standardised random effect are, in this model's one-observation-per-domain structure, the same quantity (the random-effect prediction is a domain-specific rescaling of the residual) -- both checks are shown together rather than duplicated.")),
    svg_tag(qq_svg),
    shiny::p(sprintf(i18n$t("Shapiro-Wilk normality test: W = %s, p = %s."), fmt_num(md$shapiro_resid_stat, i18n), fmt_num(md$shapiro_resid_p, i18n, digits = 3))),
    svg_tag(resid_svg),
    if (length(md$influential_domains) > 0) {
      shiny::p(sprintf(
        i18n$t("%d domain(s) flagged as high-influence (Cook's-distance analog above %s): %s."),
        length(md$influential_domains), fmt_num(md$influence_threshold, i18n), paste(md$influential_domains, collapse = ", ")
      ))
    } else {
      shiny::p(i18n$t("No domain exceeds the high-influence threshold."))
    }
  )
}

#' The bias diagnostic section (CLAUDE.md section A7.6)
#' @keywords internal
report_section_bias <- function(diagnostics, i18n) {
  bd <- diagnostics$bias_diagnostic
  shiny::div(
    id = "section-bias", class = "report-section",
    shiny::h2(i18n$t("Bias diagnostic")),
    shiny::p(i18n$t("Direct estimates are regressed on model estimates; a well-behaved model gives a slope near 1 and an intercept near 0.")),
    svg_tag(plot_bias_scatter(bd, i18n)),
    shiny::tags$table(
      shiny::tags$tr(shiny::tags$th(""), shiny::tags$th(i18n$t("Estimate")), shiny::tags$th(i18n$t("Std. error")), shiny::tags$th(i18n$t("p value")), shiny::tags$th(i18n$t("Result"))),
      shiny::tags$tr(
        shiny::tags$td(i18n$t("Slope (versus 1)")), shiny::tags$td(fmt_num(bd$slope, i18n)), shiny::tags$td(fmt_num(bd$slope_se, i18n)),
        shiny::tags$td(fmt_num(bd$slope_p, i18n, digits = 3)), shiny::tags$td(if (bd$slope_ok) i18n$t("OK") else i18n$t("Flagged"))
      ),
      shiny::tags$tr(
        shiny::tags$td(i18n$t("Intercept (versus 0)")), shiny::tags$td(fmt_num(bd$intercept, i18n)), shiny::tags$td(fmt_num(bd$intercept_se, i18n)),
        shiny::tags$td(fmt_num(bd$intercept_p, i18n, digits = 3)), shiny::tags$td(if (bd$intercept_ok) i18n$t("OK") else i18n$t("Flagged"))
      )
    )
  )
}

#' The efficiency diagnostic section (CLAUDE.md section A7.7)
#' @keywords internal
report_section_efficiency <- function(diagnostics, i18n) {
  ed <- diagnostics$efficiency_diagnostic
  shiny::div(
    id = "section-efficiency", class = "report-section",
    shiny::h2(i18n$t("Efficiency diagnostic")),
    svg_tag(plot_cv_comparison(ed, i18n)),
    shiny::p(sprintf(
      i18n$t("Mean CV reduction: %s. Median CV reduction: %s. Aggregate RRMSE: direct %s, model %s (%s reduction)."),
      fmt_num(ed$mean_cv_reduction, i18n, percent = TRUE), fmt_num(ed$median_cv_reduction, i18n, percent = TRUE),
      fmt_num(ed$direct_rrmse, i18n), fmt_num(ed$model_rrmse, i18n), fmt_num(ed$rrmse_reduction, i18n, percent = TRUE)
    ))
  )
}

#' The shrinkage-behaviour section (CLAUDE.md section A7.8)
#' @keywords internal
report_section_shrinkage <- function(diagnostics, i18n) {
  svg <- plot_shrinkage(diagnostics$shrinkage_data, i18n)
  shiny::div(
    id = "section-shrinkage", class = "report-section",
    shiny::h2(i18n$t("Shrinkage behaviour")),
    shiny::p(i18n$t("Domains with a smaller achieved sample size shrink further towards the regression prediction; domains with a larger sample size stay closer to their own direct estimate.")),
    if (!is.null(svg)) svg_tag(svg) else shiny::p(class = "text-muted", i18n$t("Sample size per domain was not provided, so this plot is not available."))
  )
}

#' The quality-classification section (CLAUDE.md section A7.9)
#' @keywords internal
report_section_quality <- function(diagnostics, i18n, config = sae_diagnostics_config) {
  q <- diagnostics$quality
  counts <- table(factor(q$quality_class, levels = c("quality_publishable", "quality_caution", "quality_not_recommended", "quality_unknown")))
  shiny::div(
    id = "section-quality", class = "report-section",
    shiny::h2(i18n$t("Quality classification")),
    shiny::p(sprintf(
      i18n$t("Thresholds (adjustable, not authoritative): CV at most %s publishable, CV at most %s publish with caution, above that not recommended for publication."),
      fmt_num(config$cv_threshold_publishable, i18n, percent = TRUE), fmt_num(config$cv_threshold_caution, i18n, percent = TRUE)
    )),
    shiny::tags$table(
      shiny::tags$tr(shiny::tags$th(i18n$t("Publishable")), shiny::tags$th(i18n$t("Publish with caution")), shiny::tags$th(i18n$t("Not recommended")), shiny::tags$th(i18n$t("Unknown"))),
      shiny::tags$tr(
        shiny::tags$td(counts[["quality_publishable"]]), shiny::tags$td(counts[["quality_caution"]]),
        shiny::tags$td(counts[["quality_not_recommended"]]), shiny::tags$td(counts[["quality_unknown"]])
      )
    ),
    shiny::p(i18n$t("Out-of-sample domains rest entirely on the model's synthetic prediction and are flagged accordingly wherever estimates are shown."))
  )
}

#' Warnings and limitations (CLAUDE.md section A7.10)
#' @keywords internal
report_section_warnings <- function(diagnostics, i18n) {
  shiny::div(
    id = "section-warnings", class = "report-section",
    shiny::h2(i18n$t("Warnings and limitations")),
    if (length(diagnostics$warnings) > 0) {
      shiny::tags$ul(lapply(diagnostics$warnings, function(w) shiny::tags$li(format_issue(i18n, w))))
    } else {
      shiny::p(i18n$t("No warnings were raised during this run."))
    },
    shiny::p(i18n$t("Out-of-sample domains rest entirely on the model: there is no direct estimate to compare them against, and their apparent precision reflects only the regression, not any domain-specific information."))
  )
}

#' Determine the report's section order
#'
#' The single function this phase's key test targets. When the verdict
#' leads with failure, `"verdict"` is the very first section, ahead of
#' even run metadata; a passing verdict places it second, immediately
#' after metadata, so it is still prominent without displacing the run
#' context every report opens with. This function contains the entire
#' ordering decision -- [build_report()] does no further reordering -- so
#' a test can assert on its output alone and know the rendered document
#' will match it.
#'
#' @param verdict Result of [compute_report_verdict()].
#' @return Character vector of section keys, in render order. Keys not
#'   present in a given run (e.g. `"selection_path"` when selection was
#'   never run) are filtered out by [build_report()], not here.
report_section_order <- function(verdict) {
  rest <- c(
    "data_summary", "selection_path", "model_output", "model_diagnostics",
    "bias", "efficiency", "shrinkage", "quality", "warnings"
  )
  if (isTRUE(verdict$leads_with_failure)) {
    c("verdict", "metadata", rest)
  } else {
    c("metadata", "verdict", rest)
  }
}

#' Build the full self-contained HTML report
#'
#' Assembles every section from [run_diagnostics()]'s output (plus the
#' optional Phase 4 selection result) in the order [report_section_order()]
#' determines, and wraps them in a minimal, self-contained HTML document:
#' inline `<style>` (no external stylesheet), inline SVG plots (no image
#' files), and the `inst/report/print.css` print stylesheet embedded via a
#' `@media print` block so the browser's own print-to-PDF produces a
#' sensible paginated document (see CLAUDE.md section A7's note on why
#' this replaces Quarto/Pandoc rendering).
#'
#' @param diagnostics Result of [run_diagnostics()].
#' @param meta A list: `file_name`, `file_hash`, `row_count`,
#'   `mode_label_key` (an i18n key, e.g. one of the two registered
#'   estimation methods' `label_key`), `run_date`, `app_version`.
#' @param i18n A `shiny.i18n::Translator`.
#' @param selection Optional result of
#'   [select_auxiliaries_with_contrast()]; `NULL` omits the selection-path
#'   section entirely.
#' @param config List as [sae_diagnostics_config].
#' @param print_css Character, the contents of `inst/report/print.css`, to
#'   embed inline so the exported HTML remains a single self-contained file.
#' @return Character scalar: the complete `<!DOCTYPE html>...` document.
build_report <- function(diagnostics, meta, i18n, selection = NULL, config = sae_diagnostics_config, print_css = "") {
  sections <- list(
    verdict = report_section_verdict(diagnostics, i18n),
    metadata = report_section_metadata(meta, i18n),
    data_summary = report_section_data_summary(diagnostics, i18n),
    selection_path = report_section_selection_path(selection, i18n),
    model_output = report_section_model_output(diagnostics, i18n),
    model_diagnostics = report_section_model_diagnostics(diagnostics, i18n),
    bias = report_section_bias(diagnostics, i18n),
    efficiency = report_section_efficiency(diagnostics, i18n),
    shrinkage = report_section_shrinkage(diagnostics, i18n),
    quality = report_section_quality(diagnostics, i18n, config),
    warnings = report_section_warnings(diagnostics, i18n)
  )

  order <- report_section_order(diagnostics$verdict)
  order <- order[!vapply(sections[order], is.null, logical(1))]
  body_tags <- shiny::tagList(sections[order])

  base_style <- "
body { font-family: sans-serif; max-width: 900px; margin: 0 auto; padding: 1.5rem; line-height: 1.5; }
.report-section { margin-bottom: 2.5rem; }
table { border-collapse: collapse; width: 100%; margin: 0.75rem 0; }
th, td { border: 1px solid #ccc; padding: 0.35rem 0.6rem; text-align: left; }
.verdict-fail { background: #fdecea; border: 2px solid #d9534f; padding: 1rem; border-radius: 4px; }
.verdict-pass { background: #eaf6ec; border: 2px solid #3c9a4e; padding: 1rem; border-radius: 4px; }
.report-plot svg { max-width: 100%; height: auto; }
.text-warning { color: #b8860b; }
.text-muted { color: #666; }
"

  head_html <- as.character(shiny::tagList(
    shiny::tags$meta(charset = "utf-8"),
    shiny::tags$title(sprintf("%s - %s", i18n$t("SAE_Implementor"), i18n$t("Diagnostics and report"))),
    shiny::tags$style(shiny::HTML(base_style)),
    shiny::tags$style(shiny::HTML(paste0("@media print {\n", print_css, "\n}")))
  ))

  paste0(
    "<!DOCTYPE html>\n<html lang=\"", i18n$get_key_translation(), "\">\n<head>\n", head_html, "\n</head>\n<body>\n",
    as.character(body_tags), "\n</body>\n</html>\n"
  )
}

#' Build the reproducible-settings export (CLAUDE.md section A7 / A1
#' reproducibility principle)
#'
#' A JSON document capturing every choice needed to reproduce a run from
#' the same input CSV: column-role mapping, the census/survey mode and
#' auxiliary-variance pairing, the estimation method and its parameters,
#' and (when selection was run) the criterion, search strategy, and
#' force-include/force-exclude choices. Deliberately excludes the data
#' itself and any derived estimates -- this is a recipe, not a result
#' export.
#'
#' @param validated The full validated data object.
#' @param result The uniform estimation result.
#' @param selection Optional result of
#'   [select_auxiliaries_with_contrast()].
#' @return Character scalar: pretty-printed JSON.
build_settings_export <- function(validated, result, selection = NULL) {
  settings <- list(
    app_version = as.character(utils::packageVersion("shiny")),
    roles = validated$roles,
    direct_var_input = validated$direct_var_input,
    aux_mode = validated$aux_mode,
    aux_variance_map = validated$aux_variance_map,
    estimation = list(method = result$method, variance_method = result$variance_method, mse_type = result$mse_type),
    selection = if (is.null(selection)) NULL else list(
      method = selection$primary$method, criterion = selection$primary$criterion, search = selection$primary$search,
      force_include = selection$primary$force_include, force_exclude = selection$primary$force_exclude,
      auxiliaries = selection$primary$auxiliaries
    )
  )
  jsonlite::toJSON(settings, auto_unbox = TRUE, pretty = TRUE, null = "null")
}

`%||%` <- function(a, b) if (is.null(a) || (length(a) == 1 && is.na(a))) b else a
