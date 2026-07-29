#' Dashboard data-preparation functions (CLAUDE.md section A8, Phase 6)
#'
#' Pure functions, independent of any Shiny reactivity or rendering, so they
#' can be tested directly against constructed fixtures -- the same split as
#' `R/fct_diagnostics.R` (computation) versus `R/mod_dashboard.R`
#' (Shiny wiring and htmlwidget rendering).

#' Build the estimates table (CLAUDE.md section A8, "Estimates table")
#'
#' @param result The uniform estimation result from Phase 3.
#' @param quality Result of [classify_quality()] (Phase 5).
#' @return A data frame: `domain_id`, `direct_est`, `direct_cv`, `model_est`,
#'   `model_mse`, `model_cv`, `quality_class`, `out_of_sample`.
build_estimates_table <- function(result, quality) {
  est <- result$estimates
  quality_class <- quality$quality_class[match(est$domain_id, quality$domain_id)]
  data.frame(
    domain_id = est$domain_id, direct_est = est$direct_est, direct_cv = est$direct_cv,
    model_est = est$model_est, model_mse = est$model_mse, model_cv = est$model_cv,
    quality_class = quality_class, out_of_sample = est$out_of_sample,
    stringsAsFactors = FALSE
  )
}

#' The flagged-domains panel's data (CLAUDE.md section A8, "governing view")
#'
#' Every domain that is out-of-sample, exceeds the CV threshold, is
#' high-influence, or shows large direct-versus-model divergence, each with
#' the specific reason(s) it was flagged. This is the single function the
#' flagged-domains panel, and every other view's "flagged" styling, reads
#' from -- one source of truth so a domain cannot be flagged in one view and
#' not another.
#'
#' "Exceeds the CV threshold" uses `config$cv_threshold_caution` (the
#' section A7.9 boundary above which a domain is "not recommended for
#' publication"), the more severe of the two configured CV thresholds --
#' the flagged-domains panel is deliberately conservative about what counts
#' as untrustworthy rather than firing on every domain in the merely
#' "publish with caution" band. Divergence is only defined for in-sample
#' domains (an out-of-sample domain has no direct estimate to diverge from)
#' and is measured relative to the direct estimate's own magnitude.
#'
#' @param result The uniform estimation result from Phase 3.
#' @param diagnostics Result of [run_diagnostics()] (Phase 5).
#' @param config List as [sae_diagnostics_config].
#' @return A data frame: `domain_id`, `flag_out_of_sample`, `flag_high_cv`,
#'   `flag_high_influence`, `flag_large_divergence`, `divergence` (`NA` for
#'   out-of-sample domains), `reasons` (list column, character vector of
#'   `"flag_*"` codes per domain), `n_reasons`, `any_flag`.
compute_flagged_domains <- function(result, diagnostics, config = sae_diagnostics_config) {
  est <- result$estimates
  quality <- diagnostics$quality
  influential_domains <- diagnostics$model_diagnostics$influential_domains

  flag_out_of_sample <- est$out_of_sample

  model_cv <- quality$model_cv[match(est$domain_id, quality$domain_id)]
  flag_high_cv <- !is.na(model_cv) & model_cv > config$cv_threshold_caution

  flag_high_influence <- est$domain_id %in% influential_domains

  divergence <- ifelse(
    est$out_of_sample, NA_real_,
    abs(est$direct_est - est$model_est) / abs(est$direct_est)
  )
  flag_large_divergence <- !is.na(divergence) & divergence > config$divergence_flag_threshold

  reasons <- Map(
    function(oos, cv, inf, div) {
      c(
        if (isTRUE(oos)) "flag_out_of_sample",
        if (isTRUE(cv)) "flag_high_cv",
        if (isTRUE(inf)) "flag_high_influence",
        if (isTRUE(div)) "flag_large_divergence"
      )
    },
    flag_out_of_sample, flag_high_cv, flag_high_influence, flag_large_divergence
  )
  n_reasons <- lengths(reasons)

  df <- data.frame(
    domain_id = est$domain_id,
    flag_out_of_sample = flag_out_of_sample, flag_high_cv = flag_high_cv,
    flag_high_influence = flag_high_influence, flag_large_divergence = flag_large_divergence,
    divergence = divergence, n_reasons = n_reasons, any_flag = n_reasons > 0,
    stringsAsFactors = FALSE
  )
  df$reasons <- unname(reasons)
  df
}

#' Ranking stability (CLAUDE.md section A8, "Ranking stability")
#'
#' In-sample domains only -- ranking requires a direct estimate to rank
#' against. Rank 1 is the highest estimate. `rank_change` is positive when a
#' domain moves up (towards rank 1) under the model relative to the direct
#' ranking, negative when it moves down.
#'
#' @param result The uniform estimation result from Phase 3.
#' @return A data frame: `domain_id`, `direct_est`, `model_est`,
#'   `direct_rank`, `model_rank`, `rank_change`.
compute_ranking_stability <- function(result) {
  est <- result$estimates
  in_sample <- !est$out_of_sample
  d <- data.frame(
    domain_id = est$domain_id[in_sample], direct_est = est$direct_est[in_sample],
    model_est = est$model_est[in_sample], stringsAsFactors = FALSE
  )
  d$direct_rank <- rank(-d$direct_est, ties.method = "min")
  d$model_rank <- rank(-d$model_est, ties.method = "min")
  d$rank_change <- d$direct_rank - d$model_rank
  d
}

#' Join a user-supplied boundary layer to domain-level values for the map
#'
#' A pure, geometry-agnostic join: works identically whether `boundary` is
#' a real `sf` object (production use) or a plain data frame (unit tests,
#' which do not need real polygon geometry to prove the join logic is
#' correct) -- `sf` objects are data frames with a geometry column attached,
#' and `merge()`/subsetting behave the same way on the non-geometry columns
#' either way. The rendering step that actually draws the map
#' (`render_choropleth_svg()`, `R/mod_dashboard.R`) is kept separate
#' precisely so this join can be tested without `sf`'s geometry machinery.
#'
#' @param boundary Data frame (or `sf` object) with a join column.
#' @param join_col Character, the name of `boundary`'s column identifying
#'   each area -- user-selected, per CLAUDE.md section A4's "never guess
#'   the pairing" principle applied to the map's own join, not just ME
#'   mode's auxiliary-variance pairing.
#' @param values Data frame with `domain_id` and the value column(s) to map.
#' @return `boundary` left-joined with `values` (every boundary row kept,
#'   even where no matching domain exists -- so a boundary file with more
#'   areas than the dataset still renders, just with `NA` values for the
#'   unmatched areas).
join_map_data <- function(boundary, join_col, values) {
  stopifnot(join_col %in% names(boundary))
  boundary[[join_col]] <- as.character(boundary[[join_col]])
  values <- values
  values$domain_id <- as.character(values$domain_id)
  merge(boundary, values, by.x = join_col, by.y = "domain_id", all.x = TRUE, sort = FALSE)
}
