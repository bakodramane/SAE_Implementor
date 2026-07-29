#' Single source of truth for this app's non-base R package dependencies.
#'
#' Read by both the CI workflow (.github/workflows/ci.yml, to know what to
#' install) and tools/check_declared_dependencies.R (to know what app.R and
#' R/*.R are allowed to use). Add a package here the same commit it is
#' first used in app.R or R/*.R -- see docs/DEVELOPMENT.md for the Phase 3
#' incident this exists to prevent: emdi became a genuine runtime
#' dependency without CI's install step being updated to match, and the
#' gap was invisible locally because emdi was already installed there from
#' earlier work.
# Phase 6 additions: DT (sortable/filterable estimates table) and plotly
# (interactive scatter/CV/ranking/shrinkage/residual plots, all needing
# hover-identify-the-domain per CLAUDE.md section A8) -- both pure-R-plus-
# bundled-JS htmlwidgets, no CDN fetch at render time. sf is added as an
# explicit direct dependency for R/mod_dashboard.R's optional choropleth
# map (`sf::st_read()`); it was already present transitively via emdi's
# spatial chain (Phase 0), but Phase 6 is the first code in this
# repository to call it directly, so it must be declared here too, not
# just installed as a side effect of installing emdi.
ci_declared_packages <- c(
  "shiny", "bslib", "shiny.i18n", "jsonlite", "emdi", "svglite",
  "DT", "plotly", "sf",
  "testthat", "shinytest2", "lintr"
)
