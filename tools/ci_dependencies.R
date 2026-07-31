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
#
# Phase 8 addition: textshaping. Not called anywhere in app.R/R/*.R -- it
# is svglite's own hard runtime dependency (via systemfonts) for the
# text-rendering path R/fct_report.R#render_plot_svg() exercises, and it
# is only a Suggests of systemfonts, so shinylive::export()'s automatic
# dependency scan never bundled it for the WASM build even though it was
# always present natively. Discovered in Phase 8's Gate 1 offline
# acceptance test (docs/phase-8/OFFLINE-ACCEPTANCE.md) -- report
# generation crashed under the real exported build with "there is no
# package called 'textshaping'" despite passing every native-R test.
# Declared here, and referenced (inertly) in render_plot_svg() itself, so
# both CI/native installs and the shinylive export bundle it.
#
# Phase S1 (SEBLUP build, docs/SEBLUP-PLAN.md) addition: spdep. Used
# directly by R/utils_spatial.R (knearneigh/knn2nb/dnearneigh/nb2mat) to
# build the spatial weights matrix W from domain coordinates. Already
# present transitively via emdi's spatial chain (Phase 0), and
# knearneigh/knn2nb/nb2mat were verified to run under the actual WASM
# build in the feasibility spike (docs/spatial-spike/WASM-RESULTS.md,
# D1) -- but this is the first code in this repository to call spdep
# directly, so it must be declared here too, exactly as Phase 6 did for
# sf when the choropleth first called it directly.
ci_declared_packages <- c(
  "shiny", "bslib", "shiny.i18n", "jsonlite", "emdi", "svglite", "textshaping",
  "DT", "plotly", "sf", "spdep",
  "testthat", "shinytest2", "lintr"
)
