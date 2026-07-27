#' Automatic auxiliary variable selection
#'
#' Not yet implemented. Placeholder for the Phase 4 selection core (see
#' CLAUDE.md Part B, Phase 4, and section A6). Will support stepwise and
#' exhaustive best-subset search under conditional AIC (default), AIC,
#' BIC, adjusted R-squared, and the KIC family, record the full selection
#' path, and respect force-include/force-exclude constraints. Must run
#' selection within the ME model when ME mode is active, rather than
#' selecting on the standard model and switching.
#'
#' @param ... Arguments to be defined in Phase 4.
#' @return Not yet defined.
select_auxiliaries <- function(...) {
  stop("select_auxiliaries() is not implemented until Phase 4 (see CLAUDE.md Part B).", call. = FALSE)
}
