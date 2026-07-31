#' Spatial-extension configuration
#'
#' Single configuration object for the magic numbers used across the
#' spatial input layer, per CLAUDE.md section A12.
#'
#' @format A list with `default_k` (the default number of neighbours for
#'   the k-nearest-neighbours construction method), `default_method`
#'   (`"knn"` or `"band"`), and `morans_i_alpha` (the significance level
#'   [interpret_morans_i()] uses to decide "significant" -- CLAUDE.md
#'   section A12's "no hard-coded thresholds" rule applied to the Moran's I
#'   diagnostic).
sae_spatial_config <- list(
  default_k = 5L,
  default_method = "knn",
  morans_i_alpha = 0.05
)

#' Guess spatial-input column roles from header names
#'
#' Companion to [guess_column_roles()] (`R/utils_validate.R`) for the
#' spatial-input upload: never authoritative, always presented to the user
#' for override, per CLAUDE.md section A4's "never guess the pairing"
#' discipline applied here to the coordinate columns.
#'
#' @param col_names Character vector of the uploaded coordinates file's
#'   column headers.
#' @return A list with `domain_id`, `longitude`, `latitude`, `quality`,
#'   each either one of `col_names` or `NA_character_` if no guess was
#'   found.
guess_spatial_roles <- function(col_names) {
  norm <- gsub("[^a-z0-9]", "", tolower(col_names))

  find_first <- function(exact, substr_pat = character(0)) {
    for (p in exact) {
      hit <- which(norm == p)
      if (length(hit) > 0) return(col_names[hit[1]])
    }
    for (p in substr_pat) {
      hit <- which(grepl(p, norm, fixed = TRUE))
      if (length(hit) > 0) return(col_names[hit[1]])
    }
    NA_character_
  }

  guesses <- list(
    domain_id = find_first(c("domainid", "domain", "codecommune", "id"), c("domain", "commune", "id")),
    longitude = find_first(c("longitude", "lon", "lng", "x"), c("longitude", "lon")),
    latitude = find_first(c("latitude", "lat", "y"), c("latitude", "lat")),
    quality = find_first(c("controlerequis", "qualiteappariement", "lowquality"), c("controle", "qualit", "quality"))
  )

  seen <- character(0)
  for (role in names(guesses)) {
    val <- guesses[[role]]
    if (!is.na(val)) {
      if (val %in% seen) {
        guesses[[role]] <- NA_character_
      } else {
        seen <- c(seen, val)
      }
    }
  }
  guesses
}

#' Build a spatial neighbours structure and row-standardised weights matrix
#'
#' Wraps `spdep`'s neighbour-construction and row-standardisation
#' functions -- every call fully qualified (`spdep::...`), never
#' `library()`'d, per CLAUDE.md section A11's test-environment-parity rule
#' (`tests/testthat/setup.R` does not attach `spdep`).
#' `spdep::knearneigh()`/`knn2nb()`/`nb2mat()` were verified to run
#' identically under the actual exported WASM build in the feasibility
#' spike (`docs/spatial-spike/WASM-RESULTS.md`, D1/D2); `spdep::dnearneigh()`
#' (the distance-band path) is a core sibling function in the same family
#' and was not separately spike-verified under WASM -- flagged here as a
#' residual item for Phase S6's re-verification, not assumed safe by
#' analogy alone.
#'
#' **The returned weights matrix is keyed to `domain_ids` by construction**
#' (row/col `i` corresponds to `domain_ids[i]`, and its `dimnames` carry
#' the identifiers explicitly) -- see [align_weights_to_data()] for why
#' every *consumer* must re-assert that keying by identifier rather than
#' trust it stays true after any reordering.
#'
#' Unlike a distance band, k-nearest-neighbours cannot produce an isolated
#' (zero-neighbour) domain by construction (every point gets exactly `k`
#' neighbours, as long as `k < length(domain_ids)`) -- `isolated` is
#' always empty for `method = "knn"`. A distance band can leave points
#' with no neighbour inside the radius; `isolated` surfaces those so the
#' caller can produce the CLAUDE.md-A5.5-mandated translated error rather
#' than silently feeding a degenerate row into the model.
#'
#' @param domain_ids Character vector, unique, one per point.
#' @param longitude,latitude Numeric vectors, same length and order as
#'   `domain_ids`.
#' @param method `"knn"` or `"band"`.
#' @param k Integer, number of neighbours (`method = "knn"`).
#' @param distance_km Numeric, neighbour radius in kilometres
#'   (`method = "band"`).
#' @return A list: `W` (square, row-standardised matrix, `dimnames` set to
#'   `domain_ids` on both margins), `domain_ids` (character, `W`'s row/col
#'   order -- identical to the input order), `isolated` (character vector
#'   of domain_ids with zero neighbours).
build_spatial_weights <- function(domain_ids, longitude, latitude,
                                  method = c("knn", "band"),
                                  k = sae_spatial_config$default_k,
                                  distance_km = NULL) {
  method <- match.arg(method)
  domain_ids <- as.character(domain_ids)
  stopifnot(
    length(domain_ids) == length(longitude),
    length(domain_ids) == length(latitude),
    !anyDuplicated(domain_ids)
  )
  xy <- cbind(as.numeric(longitude), as.numeric(latitude))

  # spdep emits an informational base-R warning ("neighbour object has N
  # sub-graphs") whenever the neighbour graph has more than one connected
  # component. That is a real property of the graph but an entirely
  # separate concept from a zero-neighbour (isolated) domain -- several
  # well-connected sub-graphs are not a defect, and this function's own
  # `isolated` check below independently verifies the zero-neighbour case
  # from the nb list contents, not from this warning -- so it is
  # suppressed here rather than left to clutter every caller's console
  # (including CI test output) with a non-actionable notice.
  nb <- suppressWarnings(if (identical(method, "knn")) {
    knn <- spdep::knearneigh(xy, k = k, longlat = TRUE)
    spdep::knn2nb(knn)
  } else {
    if (is.null(distance_km)) stop("distance_km is required when method = 'band'.", call. = FALSE)
    spdep::dnearneigh(xy, d1 = 0, d2 = distance_km, longlat = TRUE)
  })

  # spdep's nb-list convention marks a no-neighbour region with a single
  # element equal to 0L, rather than an empty vector -- checked explicitly
  # rather than via spdep::card() so this depends on no additional spdep
  # symbol beyond the three the spike already verified under WASM.
  nb_lengths <- vapply(nb, function(x) if (length(x) == 1L && x[1] == 0L) 0L else length(x), integer(1))
  isolated <- domain_ids[nb_lengths == 0L]

  w_mat <- suppressWarnings(spdep::nb2mat(nb, style = "W", zero.policy = TRUE))
  dimnames(w_mat) <- list(domain_ids, domain_ids)

  list(W = w_mat, domain_ids = domain_ids, isolated = isolated)
}

#' Align a weights matrix to a target domain order, by identifier
#'
#' **Invariant 3 (CLAUDE.md section A5.5).** A weights matrix must never
#' be assumed to already be in the same row order as the data it will be
#' paired with -- one that is silently misaligned by row position
#' produces plausible, wrong spatial estimates with no error raised, the
#' same failure shape as the Phase 7 gamma-subset bug. This permutes
#' (and, when `target_ids` is a strict subset of `w_domain_ids`, also
#' subsets) `w`'s rows *and* columns to match `target_ids`, keyed by
#' `domain_id` via `match()` -- never by position. Also serves as the
#' subsetting step spike finding D4 requires when out-of-sample domains
#' are excluded from a fit: subsetting changes each remaining row's
#' neighbour count, so [subset_weights_to_domains()] re-row-standardises
#' after calling this.
#'
#' This is an internal invariant-enforcement primitive, not a
#' user-facing validation step -- it fails loudly (`stop()`) rather than
#' returning a translated issue object, matching `validate_data()`'s own
#' `stopifnot()` preconditions (CLAUDE.md's "only validate at system
#' boundaries" convention: [validate_spatial_input()] is the boundary that
#' produces a translated message *before* this is ever called with data a
#' user supplied).
#'
#' @param w Square numeric matrix.
#' @param w_domain_ids Character, `w`'s current row/col order (length
#'   must equal `nrow(w)`).
#' @param target_ids Character, the order (and, if a subset, the domains)
#'   to align `w` to.
#' @return `w`, reordered/subset so row `i` / column `i` correspond to
#'   `target_ids[i]`.
align_weights_to_data <- function(w, w_domain_ids, target_ids) {
  if (nrow(w) != ncol(w)) {
    stop("align_weights_to_data(): w must be square.", call. = FALSE)
  }
  if (length(w_domain_ids) != nrow(w)) {
    stop("align_weights_to_data(): length(w_domain_ids) must equal nrow(w).", call. = FALSE)
  }
  if (anyDuplicated(w_domain_ids) > 0) {
    stop("align_weights_to_data(): w_domain_ids contains duplicate identifiers; cannot align unambiguously.", call. = FALSE)
  }
  idx <- match(as.character(target_ids), as.character(w_domain_ids))
  if (anyNA(idx)) {
    missing <- target_ids[is.na(idx)]
    stop(sprintf(
      "align_weights_to_data(): the following domain_id(s) are missing from the spatial weights matrix: %s.",
      paste(missing, collapse = ", ")
    ), call. = FALSE)
  }
  aligned <- w[idx, idx, drop = FALSE]
  dimnames(aligned) <- list(target_ids, target_ids)
  aligned
}

#' Subset a weights matrix to a domain set and re-row-standardise
#'
#' Spike finding D4 (`docs/spatial-spike/NATIVE-BASELINE.md`): `emdi`
#' requires `corMatrix` sized to the in-sample domain count when
#' out-of-sample domains are present, not the full domain count. Removing
#' rows/columns changes each remaining row's neighbour weights, so the
#' row must be re-divided by its own (new) row sum after subsetting, not
#' merely sliced -- matching the spike's own method exactly.
#'
#' **A domain can become orphaned by subsetting alone**, even when it was
#' never isolated in the original matrix: if every one of its neighbours
#' was excluded from `keep_domain_ids`, its row becomes all-zero. Dividing
#' an all-zero row by its own (zero) row sum would silently produce a
#' still-all-zero row -- a row that no longer sums to 1, quietly violating
#' the row-standardisation every downstream consumer assumes, with no
#' error raised. This is caught explicitly and reported by name rather
#' than left to surface later as an unexplained numerical anomaly (or
#' worse, an unexplained wrong estimate) -- the same silent-failure shape
#' Invariant 3 exists to prevent, just triggered by subsetting rather than
#' misordering.
#'
#' @param w Square numeric matrix, keyed to `w_domain_ids`.
#' @param w_domain_ids Character, `w`'s current row/col order.
#' @param keep_domain_ids Character, the domains to retain, in the
#'   desired output order.
#' @return The subset, re-row-standardised matrix, dimnamed to
#'   `keep_domain_ids`.
subset_weights_to_domains <- function(w, w_domain_ids, keep_domain_ids) {
  w_sub <- align_weights_to_data(w, w_domain_ids, keep_domain_ids)
  row_sums <- rowSums(w_sub)
  orphaned <- keep_domain_ids[row_sums <= .Machine$double.eps]
  if (length(orphaned) > 0) {
    stop(sprintf(
      "subset_weights_to_domains(): the following domain(s) have no remaining neighbours after subsetting and cannot be row-standardised: %s.",
      paste(orphaned, collapse = ", ")
    ), call. = FALSE)
  }
  w_sub / row_sums
}

# ---- spatial-input validation rules (mirrors R/utils_validate.R's issue-object
# contract: list(rule, severity, key, params), rendered via format_issue()) ---

check_spatial_missing_coordinates <- function(domain_ids, longitude, latitude) {
  bad <- which(is.na(longitude) | is.na(latitude))
  if (length(bad) == 0) return(list())
  list(list(
    rule = "spatial_missing_coordinates", severity = "error",
    key = "Coordinates are missing for %d domain(s): %s. Every domain needs longitude and latitude to build the spatial weights matrix.",
    params = list(length(bad), paste(domain_ids[bad], collapse = ", "))
  ))
}

check_spatial_isolated_domains <- function(isolated) {
  if (length(isolated) == 0) return(list())
  list(list(
    rule = "spatial_isolated_domain", severity = "error",
    key = "%d domain(s) have no neighbours under the current settings and cannot be used in a spatial model: %s. Increase the number of neighbours, widen the distance band, or exclude these domains.",
    params = list(length(isolated), paste(isolated, collapse = ", "))
  ))
}

check_spatial_w_shape <- function(w, expected_domain_ids) {
  if (nrow(w) != ncol(w)) {
    return(list(list(
      rule = "spatial_w_not_square", severity = "error",
      key = "The supplied spatial weights matrix is %d x %d, but it must be square.",
      params = list(nrow(w), ncol(w))
    )))
  }
  w_ids <- rownames(w)
  if (is.null(w_ids)) {
    return(list(list(
      rule = "spatial_w_unlabelled", severity = "error",
      key = "The supplied spatial weights matrix has no row/column identifiers to match against domain_id. Its first column must give each domain's identifier, and its header row must repeat those same identifiers.",
      params = list()
    )))
  }
  issues <- list()
  missing_from_w <- setdiff(as.character(expected_domain_ids), w_ids)
  if (length(missing_from_w) > 0) {
    issues[[length(issues) + 1]] <- list(
      rule = "spatial_w_missing_domains", severity = "error",
      key = "The supplied spatial weights matrix is missing %d domain(s) present in your data: %s.",
      params = list(length(missing_from_w), paste(missing_from_w, collapse = ", "))
    )
  }
  if (anyDuplicated(w_ids) > 0) {
    issues[[length(issues) + 1]] <- list(
      rule = "spatial_w_duplicate_ids", severity = "error",
      key = "The supplied spatial weights matrix has duplicate domain identifiers, so it cannot be aligned unambiguously: %s.",
      params = list(paste(unique(w_ids[duplicated(w_ids)]), collapse = ", "))
    )
  }
  issues
}

check_spatial_low_quality <- function(domain_ids, low_quality_flag) {
  # A WARNING, never an error (CLAUDE.md section A5.5 / the spike
  # RECOMMENDATION.md section 3): a flagged coordinate may still be
  # perfectly usable, but a grossly mislocated point could miswire that
  # domain's neighbours in the weights matrix, so the user must be told,
  # not silently exposed to a possibly-wrong spatial structure with no
  # warning at all.
  if (is.null(low_quality_flag) || !any(low_quality_flag, na.rm = TRUE)) return(list())
  flagged <- domain_ids[which(low_quality_flag)]
  list(list(
    rule = "spatial_low_quality_coordinates", severity = "warning",
    key = "%d domain(s) have a coordinate flagged as lower-quality in the source data: %s. A mislocated point can miswire that domain's neighbours in the spatial weights matrix; verify these coordinates if the spatial results look unexpected.",
    params = list(length(flagged), paste(flagged, collapse = ", "))
  ))
}

#' Validate a spatial input and, if valid, build the aligned weights matrix
#'
#' Mirrors [validate_data()]'s issue-list contract (CLAUDE.md section A4)
#' so the same `format_issue()`/UI rendering pattern applies unchanged.
#' Exactly one of (`longitude`,`latitude`) or `precomputed_w` drives
#' construction; the coordinates path builds the weights matrix via
#' [build_spatial_weights()], the precomputed-matrix path validates shape
#' via [check_spatial_w_shape()] and then re-keys it to `domain_ids` via
#' [align_weights_to_data()] -- never trusting the uploaded matrix's own
#' row order (Invariant 3).
#'
#' @param domain_ids Character, the main dataset's `domain_id` values, in
#'   the main dataset's row order -- this is the order the returned
#'   weights matrix is aligned to.
#' @param longitude,latitude Numeric, same length/order as `domain_ids`,
#'   or `NULL` when `precomputed_w` is supplied instead.
#' @param low_quality_flag Logical vector aligned to `domain_ids`, or
#'   `NULL`.
#' @param precomputed_w A square, dimnamed matrix (as read from an
#'   uploaded weights file), or `NULL` to build the matrix from
#'   coordinates instead.
#' @param method,k,distance_km As [build_spatial_weights()]; used only
#'   when `precomputed_w` is `NULL`.
#' @return A list: `errors`, `warnings`, `valid`, and -- only when
#'   `valid` -- `W` and `w_domain_ids`, both aligned to `domain_ids`.
validate_spatial_input <- function(domain_ids, longitude = NULL, latitude = NULL,
                                   low_quality_flag = NULL, precomputed_w = NULL,
                                   method = "knn", k = sae_spatial_config$default_k,
                                   distance_km = NULL) {
  domain_ids <- as.character(domain_ids)
  errors <- list()
  warnings <- list()
  empty_result <- function() list(errors = errors, warnings = warnings, valid = FALSE, W = NULL, w_domain_ids = NULL)

  if (!is.null(precomputed_w)) {
    errors <- c(errors, check_spatial_w_shape(precomputed_w, domain_ids))
    if (length(errors) > 0) return(empty_result())
    aligned <- align_weights_to_data(precomputed_w, rownames(precomputed_w), domain_ids)
    warnings <- c(warnings, check_spatial_low_quality(domain_ids, low_quality_flag))
    return(list(errors = errors, warnings = warnings, valid = TRUE, W = aligned, w_domain_ids = domain_ids))
  }

  errors <- c(errors, check_spatial_missing_coordinates(domain_ids, longitude, latitude))
  if (length(errors) > 0) return(empty_result())

  built <- build_spatial_weights(domain_ids, longitude, latitude, method = method, k = k, distance_km = distance_km)
  errors <- c(errors, check_spatial_isolated_domains(built$isolated))
  warnings <- c(warnings, check_spatial_low_quality(domain_ids, low_quality_flag))
  if (length(errors) > 0) return(empty_result())

  list(errors = errors, warnings = warnings, valid = TRUE, W = built$W, w_domain_ids = built$domain_ids)
}

#' Parse an uploaded precomputed spatial-weights-matrix CSV
#'
#' Expected shape: the first column holds domain identifiers (any header
#' name), every other column is one domain, and the column HEADER names
#' must themselves be domain identifiers, so the matrix is self-describing
#' and [align_weights_to_data()] can key it -- never assuming its row/
#' column order matches the main dataset (Invariant 3).
#'
#' @param path Character, path to the uploaded CSV.
#' @return A list with `ok`. On success: `W` (square numeric matrix,
#'   `dimnames` set from the first column's values and the header row).
#'   On failure: `key`/`params` as an i18n issue template.
read_precomputed_weights_csv <- function(path) {
  df <- tryCatch(
    utils::read.csv(path, stringsAsFactors = FALSE, check.names = FALSE, na.strings = c("NA", "N/A", "")),
    error = function(e) NULL
  )
  if (is.null(df) || ncol(df) < 2) {
    return(list(
      ok = FALSE,
      key = "The weights-matrix file could not be read, or has fewer than two columns. Its first column must give each domain's identifier, one further column per domain.",
      params = list()
    ))
  }
  ids <- as.character(df[[1]])
  mat <- as.matrix(df[, -1, drop = FALSE])
  # A non-numeric value here (untrusted user upload) triggers R's own
  # "NAs introduced by coercion" warning; the anyNA() check immediately
  # below is exactly how that case is meant to be caught and reported as
  # a translated issue, so the underlying base warning is expected noise,
  # not a bug -- suppressed rather than left to clutter the console.
  suppressWarnings(storage.mode(mat) <- "double")
  if (anyNA(mat)) {
    return(list(
      ok = FALSE,
      key = "The weights-matrix file contains non-numeric or missing value(s) outside its first (identifier) column.",
      params = list()
    ))
  }
  dimnames(mat) <- list(ids, names(df)[-1])
  list(ok = TRUE, W = mat)
}

# ---- Moran's I: the diagnostic that JUSTIFIES the spatial model (Phase S3, CLAUDE.md A5.5) ---
#
# The spatial model borrows strength from neighbouring domains; that is
# only a good idea if the data actually show spatial autocorrelation. This
# lets a user check that on their own data rather than assume it because
# the auxiliaries happen to come from a census.

#' Compute Moran's I for a set of values against a spatial weights matrix
#'
#' Re-keys/subsets `w` to `domain_ids` via [subset_weights_to_domains()]
#' (Invariant 3, CLAUDE.md section A5.5: `w`'s existing row order is never
#' trusted) -- this also re-row-standardises when `domain_ids` is a strict
#' subset of `w_domain_ids`, which is exactly the case when computing
#' Moran's I on direct estimates with out-of-sample domains present (they
#' have no direct estimate to test).
#'
#' Builds the `listw` object directly from the matrix via
#' `spdep::mat2listw()`, since neither [build_spatial_weights()] nor the
#' precomputed-W upload path retains the underlying `spdep` neighbour
#' (`nb`) list -- verified to run under native R (this phase's own
#' exploration); not separately spike-verified under WASM (see
#' `docs/spatial-spike/WASM-RESULTS.md`), flagged for Phase S6
#' re-verification alongside `spdep::dnearneigh()`, which carries the
#' identical caveat for the same reason.
#'
#' `alternative = "two.sided"` is a deliberate departure from
#' `spdep::moran.test()`'s own default (`"greater"`, one-sided for positive
#' autocorrelation only): [interpret_morans_i()] must also recognise
#' significant NEGATIVE autocorrelation (neighbouring domains more
#' DIFFERENT than chance), which the one-sided default would silently
#' mis-report as "not significant" regardless of how extreme it was.
#'
#' @param values Numeric vector.
#' @param domain_ids Character, same length/order as `values`.
#' @param w Square weights matrix (any row/col order; need not already be
#'   restricted to `domain_ids`).
#' @param w_domain_ids Character, `w`'s current row/col order.
#' @return A list: `statistic`, `expectation`, `variance`, `p_value`, `n`.
compute_morans_i <- function(values, domain_ids, w, w_domain_ids) {
  domain_ids <- as.character(domain_ids)
  stopifnot(length(values) == length(domain_ids))
  w_use <- subset_weights_to_domains(w, w_domain_ids, domain_ids)
  # Same informational, non-actionable "neighbour object has N sub-graphs"
  # warning documented and suppressed in build_spatial_weights() above --
  # several disconnected neighbour components is a real graph property, not
  # a defect, and is unrelated to the zero-neighbour (isolated-domain) case
  # that IS caught and surfaced elsewhere.
  listw <- suppressWarnings(spdep::mat2listw(w_use, style = "W", zero.policy = TRUE))
  mt <- spdep::moran.test(values, listw, zero.policy = TRUE, alternative = "two.sided")
  list(
    statistic = unname(mt$estimate[["Moran I statistic"]]),
    expectation = unname(mt$estimate[["Expectation"]]),
    variance = unname(mt$estimate[["Variance"]]),
    p_value = mt$p.value,
    n = length(values)
  )
}

#' Plain-language interpretation of a Moran's I result
#'
#' Returns an issue-shaped object (`key`/`params`, [format_issue()]-compatible)
#' rather than raw text, so the EN/FR wording goes through the same single
#' source of truth (`inst/i18n/translations.json`) as every other message
#' in the app.
#'
#' @param mi A result from [compute_morans_i()].
#' @param alpha Numeric significance level.
#' @return A list: `key`, `params`, `significant` (logical), `direction`
#'   (`"positive"`/`"negative"`/`"none"`).
interpret_morans_i <- function(mi, alpha = sae_spatial_config$morans_i_alpha) {
  significant <- !is.na(mi$p_value) && mi$p_value < alpha
  direction <- if (!significant) "none" else if (mi$statistic > mi$expectation) "positive" else "negative"

  key <- switch(direction,
    positive = "Moran's I = %.4f (p = %.4g): positive and statistically significant spatial autocorrelation. Domains that are close to each other tend to have more similar values than distant domains do -- evidence in favour of the spatial model.",
    negative = "Moran's I = %.4f (p = %.4g): negative and statistically significant spatial autocorrelation. Neighbouring domains tend to have more DIFFERENT values than distant domains do -- unusual for most agricultural or socio-economic data; check the neighbour structure before concluding the spatial model is warranted.",
    "Moran's I = %.4f (p = %.4g): no statistically significant spatial autocorrelation detected. This does not rule out a spatial model, but it does not provide positive evidence for one either -- the standard (non-spatial) model may serve just as well."
  )
  list(key = key, params = list(mi$statistic, mi$p_value), significant = significant, direction = direction)
}

#' Compute the Moran's I spatial-autocorrelation diagnostic pair (CLAUDE.md A5.5)
#'
#' Two Moran's I tests, both from the same domain_id-keyed `W`:
#' 1. **Direct estimates** (in-sample domains only, since out-of-sample
#'    domains have none): is there spatial pattern in the raw data at all?
#' 2. **Regression residuals**: after regressing the direct estimates on
#'    the currently mapped auxiliaries (plain OLS, in-sample domains),
#'    does spatial pattern remain? This is the sharper of the two
#'    diagnostics (CLAUDE.md's spike, `docs/spatial-spike/NATIVE-BASELINE.md`
#'    D5, found exactly this pattern on real data: direct estimates alone
#'    can show no significant autocorrelation while the residual after
#'    accounting for auxiliaries shows strong, highly significant
#'    autocorrelation, or vice versa).
#'
#' Deliberately computed via a plain `stats::lm()` fit here rather than by
#' requiring a Fay-Herriot model (standard or spatial) to already have been
#' run: this diagnostic exists precisely to help decide *whether to run the
#' spatial model in the first place*, so it must not depend on having run
#' it (or any FH fit) already. The spike's own D5 residual (`direct_est -
#' Xb` using the spatial fit's own regression coefficients) is numerically
#' close to an OLS residual on the same auxiliaries -- both are testing the
#' same thing, "spatial pattern left over after the linear auxiliary
#' effect" -- so OLS is used here as the self-contained equivalent.
#'
#' @param validated The full validated data object from [validate_data()].
#' @param spatial The validated spatial input from [validate_spatial_input()].
#'   Must have `valid == TRUE`.
#' @return A list: `direct` (a [compute_morans_i()] result), `residual`
#'   (a [compute_morans_i()] result, or `NULL` if the regression could not
#'   be fit -- e.g. too few in-sample domains relative to auxiliaries).
compute_spatial_diagnostics <- function(validated, spatial) {
  stopifnot(isTRUE(spatial$valid))
  in_sample <- !validated$out_of_sample
  domain_ids <- as.character(validated$data[[validated$roles$domain_id]])[in_sample]
  direct <- suppressWarnings(as.numeric(as.character(validated$data[[validated$roles$direct_est]])))[in_sample]

  direct_mi <- compute_morans_i(direct, domain_ids, spatial$W, spatial$w_domain_ids)

  auxiliaries <- validated$roles$auxiliaries
  rhs <- if (length(auxiliaries) == 0) "1" else paste(auxiliaries, collapse = " + ")
  df <- validated$data[in_sample, , drop = FALSE]
  df[[".direct"]] <- direct
  ols <- tryCatch(stats::lm(stats::as.formula(paste(".direct ~", rhs)), data = df), error = function(e) NULL)

  residual_mi <- if (!is.null(ols)) {
    compute_morans_i(stats::residuals(ols), domain_ids, spatial$W, spatial$w_domain_ids)
  } else {
    NULL
  }

  list(direct = direct_mi, residual = residual_mi)
}
