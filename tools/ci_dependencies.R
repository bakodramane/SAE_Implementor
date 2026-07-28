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
ci_declared_packages <- c(
  "shiny", "bslib", "shiny.i18n", "jsonlite", "emdi", "svglite",
  "testthat", "shinytest2", "lintr"
)
