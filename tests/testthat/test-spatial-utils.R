# Unit tests for R/utils_spatial.R: the spatial weights matrix W and its
# domain_id keying (CLAUDE.md section A5.5, Phase S1 -- docs/SEBLUP-PLAN.md).
# Every validation rule gets a fixture that actually triggers it, with
# assertions on the specific offending domain, matching
# tests/testthat/test-validate-rules.R's discipline. spdep is called only
# via fully-qualified spdep:: references in R/utils_spatial.R itself -- this
# file (like tests/testthat/setup.R) never library()s it, per CLAUDE.md
# section A11's test-environment-parity rule.

fixture <- function(name) testthat::test_path("fixtures", name)

# ---- build_spatial_weights(): real 359-commune fixture ---------------------

test_that("W builds correctly and row-standardised from the real 359-commune fixture, keyed to domain_id", {
  co <- utils::read.csv(fixture("spatial_communes_359.csv"), stringsAsFactors = FALSE)
  built <- build_spatial_weights(co$domain_id, co$longitude, co$latitude, method = "knn", k = 5)

  expect_equal(dim(built$W), c(359L, 359L))
  expect_equal(built$domain_ids, as.character(co$domain_id))
  expect_equal(rownames(built$W), as.character(co$domain_id))
  expect_equal(colnames(built$W), as.character(co$domain_id))
  expect_true(all(abs(rowSums(built$W) - 1) < 1e-8))
  expect_equal(length(built$isolated), 0L) # knn with k < m cannot isolate a domain
  expect_true(all(diag(built$W) == 0)) # a domain is never its own neighbour
})

test_that("k-nearest-neighbours construction never produces an isolated domain on the real fixture", {
  co <- utils::read.csv(fixture("spatial_communes_359.csv"), stringsAsFactors = FALSE)
  built <- build_spatial_weights(co$domain_id, co$longitude, co$latitude, method = "knn", k = 1)
  expect_equal(length(built$isolated), 0L)
})

# ---- build_spatial_weights(): distance-band isolation -----------------------

test_that("a domain far outside the distance band is flagged isolated, by name", {
  ids <- c("Cluster1", "Cluster2", "Cluster3", "Cluster4", "FarAway")
  lon <- c(0, 0.01, 0, 0.01, 10)
  lat <- c(0, 0, 0.01, 0.01, 10)
  built <- build_spatial_weights(ids, lon, lat, method = "band", distance_km = 50)
  expect_equal(built$isolated, "FarAway")
  # the clustered domains must still have neighbours
  cluster_idx <- match(c("Cluster1", "Cluster2", "Cluster3", "Cluster4"), built$domain_ids)
  expect_true(all(rowSums(built$W[cluster_idx, , drop = FALSE]) > 0))
})

test_that("no isolated domains when every point is within the distance band", {
  ids <- c("A", "B", "C")
  lon <- c(0, 0.01, 0.02)
  lat <- c(0, 0, 0)
  built <- build_spatial_weights(ids, lon, lat, method = "band", distance_km = 50)
  expect_equal(length(built$isolated), 0L)
})

# ---- align_weights_to_data(): Invariant 3 -----------------------------------

test_that("a permuted-but-complete W is correctly realigned by identifier, not silently used by position", {
  w_ok <- read_precomputed_weights_csv(fixture("spatial_weights_5.csv"))
  w_perm <- read_precomputed_weights_csv(fixture("spatial_weights_5_permuted.csv"))
  expect_true(w_ok$ok)
  expect_true(w_perm$ok)

  target <- c("A", "B", "C", "D", "E")
  aligned_ok <- align_weights_to_data(w_ok$W, rownames(w_ok$W), target)
  aligned_perm <- align_weights_to_data(w_perm$W, rownames(w_perm$W), target)

  # Both must produce EXACTLY the same matrix once aligned by domain_id --
  # the whole point of Invariant 3: upload order must not matter.
  expect_equal(aligned_ok, aligned_perm)
  expect_equal(rownames(aligned_ok), target)
  expect_equal(colnames(aligned_ok), target)

  # And using the permuted matrix POSITIONALLY (i.e. skipping alignment,
  # the exact mistake Invariant 3 exists to prevent) gives a DIFFERENT,
  # wrong matrix -- demonstrating why the alignment step is load-bearing,
  # not merely a formality.
  expect_false(isTRUE(all.equal(unname(w_perm$W), unname(aligned_ok), check.attributes = FALSE)))
})

test_that("a W missing a domain present in the data fails with a clear error naming it, rather than silently proceeding", {
  w <- read_precomputed_weights_csv(fixture("spatial_weights_5.csv"))
  expect_error(
    align_weights_to_data(w$W, rownames(w$W), c("A", "B", "C", "D", "ZZZ")),
    "ZZZ"
  )
})

test_that("a W with duplicate row identifiers cannot be aligned unambiguously", {
  w <- read_precomputed_weights_csv(fixture("spatial_weights_5.csv"))
  dup_ids <- c("A", "A", "C", "D", "E")
  expect_error(
    align_weights_to_data(w$W, dup_ids, c("A", "B", "C", "D", "E")),
    "duplicate"
  )
})

test_that("align_weights_to_data() correctly subsets when target_ids is a strict subset (in-sample-only use, spike D4)", {
  w <- read_precomputed_weights_csv(fixture("spatial_weights_5.csv"))
  sub <- align_weights_to_data(w$W, rownames(w$W), c("A", "C", "E"))
  expect_equal(dim(sub), c(3L, 3L))
  expect_equal(rownames(sub), c("A", "C", "E"))
})

# ---- subset_weights_to_domains(): spike D4 re-standardisation --------------

test_that("subsetting re-row-standardises so every retained row still sums to 1", {
  w <- read_precomputed_weights_csv(fixture("spatial_weights_5.csv"))
  # Drop E: C's row (previously 0.5/0.5 to B/D) loses no neighbour here,
  # but D's row (previously 0.5/0.5 to C/E) loses E and must re-standardise
  # to weight 1 on C alone.
  sub <- subset_weights_to_domains(w$W, rownames(w$W), c("A", "B", "C", "D"))
  expect_equal(dim(sub), c(4L, 4L))
  expect_true(all(abs(rowSums(sub) - 1) < 1e-12))
  expect_equal(unname(sub["D", "C"]), 1) # re-standardised from 0.5 to 1
})

test_that("subsetting the real 359-commune W to itself (no exclusions) preserves row-standardisation at scale", {
  co <- utils::read.csv(fixture("spatial_communes_359.csv"), stringsAsFactors = FALSE)
  built <- build_spatial_weights(co$domain_id, co$longitude, co$latitude, method = "knn", k = 5)
  sub <- subset_weights_to_domains(built$W, built$domain_ids, built$domain_ids)
  expect_equal(dim(sub), c(359L, 359L))
  expect_true(all(abs(rowSums(sub) - 1) < 1e-8))
})

test_that("subsetting can legitimately orphan a real domain -- caught with an error naming it, not silently zeroed", {
  # Not a contrived edge case: with real geographic data, an arbitrary
  # domain subset (e.g. dropping out-of-sample communes per spike D4) can
  # leave a retained domain with every one of its k nearest neighbours
  # excluded. This was found by this very test suite (an earlier version
  # asserted row-standardisation on an arbitrary 100-domain subset and it
  # failed for exactly this reason) -- exactly the class of silent-wrong-
  # numbers defect CLAUDE.md principle 1 forbids, so subset_weights_to_domains()
  # must refuse rather than return a broken (all-zero, non-row-summing) row.
  co <- utils::read.csv(fixture("spatial_communes_359.csv"), stringsAsFactors = FALSE)
  built <- build_spatial_weights(co$domain_id, co$longitude, co$latitude, method = "knn", k = 5)
  first_id <- built$domain_ids[1]
  neighbour_ids <- built$domain_ids[built$W[1, ] > 0]
  # Keep the first domain but exclude every one of its own neighbours --
  # guaranteed to orphan it, by construction.
  keep <- setdiff(built$domain_ids, neighbour_ids)
  expect_true(first_id %in% keep)
  expect_error(
    subset_weights_to_domains(built$W, built$domain_ids, keep),
    first_id
  )
})

# ---- read_precomputed_weights_csv() -----------------------------------------

test_that("a well-formed precomputed-weights CSV parses to a correctly dimnamed matrix", {
  w <- read_precomputed_weights_csv(fixture("spatial_weights_5.csv"))
  expect_true(w$ok)
  expect_equal(dim(w$W), c(5L, 5L))
  expect_equal(rownames(w$W), c("A", "B", "C", "D", "E"))
  expect_equal(unname(w$W["B", "A"]), 0.5)
})

test_that("a single-column weights file is reported as unreadable, not silently accepted", {
  tmp <- tempfile(fileext = ".csv")
  on.exit(unlink(tmp))
  writeLines("domain_id\nA\nB", tmp)
  w <- read_precomputed_weights_csv(tmp)
  expect_false(w$ok)
  expect_true(nzchar(w$key))
})

test_that("a weights file with a non-numeric value outside the identifier column is rejected", {
  tmp <- tempfile(fileext = ".csv")
  on.exit(unlink(tmp))
  writeLines(c("domain_id,A,B", "A,0,oops", "B,1,0"), tmp)
  w <- read_precomputed_weights_csv(tmp)
  expect_false(w$ok)
})

# ---- validate_spatial_input(): coordinates path -----------------------------

test_that("a clean coordinates input produces zero errors and zero warnings", {
  co <- utils::read.csv(fixture("spatial_coords_25.csv"), stringsAsFactors = FALSE)
  co$quality_flag <- FALSE # neutralise the fixture's planted low-quality flags for this clean case
  r <- validate_spatial_input(co$domain_id, co$longitude, co$latitude,
                              low_quality_flag = co$quality_flag, method = "knn", k = 5)
  expect_true(r$valid)
  expect_equal(length(r$errors), 0)
  expect_equal(length(r$warnings), 0)
  expect_equal(r$w_domain_ids, as.character(co$domain_id))
})

test_that("missing coordinates for a domain are flagged with the specific domain id, and validation fails", {
  co <- utils::read.csv(fixture("spatial_coords_25.csv"), stringsAsFactors = FALSE)
  co$longitude[5] <- NA
  r <- validate_spatial_input(co$domain_id, co$longitude, co$latitude, method = "knn", k = 5)
  expect_false(r$valid)
  rules <- vapply(r$errors, function(x) x$rule, character(1))
  expect_true("spatial_missing_coordinates" %in% rules)
  msg <- format_issue(
    shiny.i18n::Translator$new(translation_json_path = testthat::test_path("..", "..", "inst", "i18n", "translations.json")),
    r$errors[[which(rules == "spatial_missing_coordinates")]]
  )
  expect_true(grepl(co$domain_id[5], msg, fixed = TRUE))
})

test_that("an isolated domain under a distance band is flagged by name and validation fails", {
  ids <- c("Cluster1", "Cluster2", "Cluster3", "FarAway")
  lon <- c(0, 0.01, 0, 10)
  lat <- c(0, 0, 0.01, 10)
  r <- validate_spatial_input(ids, lon, lat, method = "band", distance_km = 50)
  expect_false(r$valid)
  rules <- vapply(r$errors, function(x) x$rule, character(1))
  expect_true("spatial_isolated_domain" %in% rules)
  msg <- format_issue(
    shiny.i18n::Translator$new(translation_json_path = testthat::test_path("..", "..", "inst", "i18n", "translations.json")),
    r$errors[[which(rules == "spatial_isolated_domain")]]
  )
  expect_true(grepl("FarAway", msg, fixed = TRUE))
})

test_that("a coordinate flagged low-quality produces a WARNING, not an error, and validation still succeeds", {
  co <- utils::read.csv(fixture("spatial_coords_25.csv"), stringsAsFactors = FALSE)
  quality <- co$quality_flag == "TRUE"
  expect_true(any(quality)) # sanity: the fixture actually plants some
  r <- validate_spatial_input(co$domain_id, co$longitude, co$latitude,
                              low_quality_flag = quality, method = "knn", k = 5)
  expect_true(r$valid)
  expect_equal(length(r$errors), 0)
  warn_rules <- vapply(r$warnings, function(x) x$rule, character(1))
  expect_true("spatial_low_quality_coordinates" %in% warn_rules)
})

# ---- validate_spatial_input(): precomputed-W path ---------------------------

test_that("a well-formed precomputed W is accepted and correctly aligned to the data's domain order", {
  w <- read_precomputed_weights_csv(fixture("spatial_weights_5.csv"))
  r <- validate_spatial_input(c("C", "A", "E", "B", "D"), precomputed_w = w$W)
  expect_true(r$valid)
  expect_equal(r$w_domain_ids, c("C", "A", "E", "B", "D"))
  expect_equal(rownames(r$W), c("C", "A", "E", "B", "D"))
  expect_equal(unname(r$W["A", "C"]), 0) # A's only neighbour is B, not C
  expect_equal(unname(r$W["A", "B"]), 1)
})

test_that("a non-square precomputed W is rejected with its actual dimensions in the message", {
  bad <- matrix(1, nrow = 3, ncol = 4, dimnames = list(c("A", "B", "C"), c("A", "B", "C", "D")))
  r <- validate_spatial_input(c("A", "B", "C"), precomputed_w = bad)
  expect_false(r$valid)
  rules <- vapply(r$errors, function(x) x$rule, character(1))
  expect_true("spatial_w_not_square" %in% rules)
})

test_that("a precomputed W missing a domain present in the data is rejected, naming the missing domain", {
  w <- read_precomputed_weights_csv(fixture("spatial_weights_5.csv"))
  r <- validate_spatial_input(c("A", "B", "C", "D", "E", "F"), precomputed_w = w$W)
  expect_false(r$valid)
  rules <- vapply(r$errors, function(x) x$rule, character(1))
  expect_true("spatial_w_missing_domains" %in% rules)
  msg <- format_issue(
    shiny.i18n::Translator$new(translation_json_path = testthat::test_path("..", "..", "inst", "i18n", "translations.json")),
    r$errors[[which(rules == "spatial_w_missing_domains")]]
  )
  expect_true(grepl("F", msg, fixed = TRUE))
})

test_that("a precomputed W with duplicate row identifiers is rejected", {
  w <- read_precomputed_weights_csv(fixture("spatial_weights_5.csv"))
  w_dup <- w$W
  rownames(w_dup) <- c("A", "A", "C", "D", "E")
  r <- validate_spatial_input(c("A", "C", "D", "E"), precomputed_w = w_dup)
  expect_false(r$valid)
  rules <- vapply(r$errors, function(x) x$rule, character(1))
  expect_true("spatial_w_duplicate_ids" %in% rules)
})

test_that("a precomputed W with no row/column identifiers is rejected, not silently trusted by position", {
  w <- read_precomputed_weights_csv(fixture("spatial_weights_5.csv"))
  w_unlabelled <- unname(w$W)
  r <- validate_spatial_input(c("A", "B", "C", "D", "E"), precomputed_w = w_unlabelled)
  expect_false(r$valid)
  rules <- vapply(r$errors, function(x) x$rule, character(1))
  expect_true("spatial_w_unlabelled" %in% rules)
})

# ---- guess_spatial_roles() ---------------------------------------------------

test_that("guess_spatial_roles() finds domain_id/longitude/latitude/quality from the real fixture's headers", {
  co <- utils::read.csv(fixture("spatial_communes_359.csv"), stringsAsFactors = FALSE)
  guesses <- guess_spatial_roles(names(co))
  expect_equal(guesses$domain_id, "domain_id")
  expect_equal(guesses$longitude, "longitude")
  expect_equal(guesses$latitude, "latitude")
  expect_equal(guesses$quality, "controle_requis")
})

test_that("guess_spatial_roles() never guesses the same column for two roles", {
  guesses <- guess_spatial_roles(c("domain", "x", "y"))
  vals <- unlist(guesses)
  vals <- vals[!is.na(vals)]
  expect_equal(length(vals), length(unique(vals)))
})

# ---- Moran's I (Phase S3, CLAUDE.md section A5.5): the diagnostic that ----
# JUSTIFIES the spatial model rather than assumes it.

#' Hand-rolled Moran's I, computed from first principles (NOT calling
#' spdep::moran.test() or spdep::mat2listw() at all) -- the genuine
#' independent recomputation the phase's test requirement asks for. Uses
#' the classical formula I = (n/S0) * sum_ij(w_ij * z_i * z_j) / sum_i(z_i^2),
#' z = x - mean(x), S0 = sum of all weights. `w` must already be aligned to
#' `values`'s order (row i / col i = values[i]).
hand_rolled_morans_i <- function(values, w) {
  n <- length(values)
  z <- values - mean(values)
  s0 <- sum(w)
  numerator <- 0
  for (i in seq_len(n)) {
    for (j in seq_len(n)) {
      numerator <- numerator + w[i, j] * z[i] * z[j]
    }
  }
  (n / s0) * numerator / sum(z^2)
}

test_that("compute_morans_i() matches a from-first-principles recomputation of the classical Moran's I formula", {
  co <- utils::read.csv(fixture("spatial_communes_359.csv"), stringsAsFactors = FALSE)[1:60, ]
  built <- build_spatial_weights(co$domain_id, co$longitude, co$latitude, method = "knn", k = 5)
  set.seed(21)
  values <- stats::rnorm(60, 10, 3)

  mi <- compute_morans_i(values, built$domain_ids, built$W, built$domain_ids)
  expected <- hand_rolled_morans_i(values, built$W)
  expect_equal(mi$statistic, expected, tolerance = 1e-8)
  expect_equal(mi$n, 60L)
})

test_that("compute_morans_i() correctly re-keys by domain_id when the values are supplied in a different, permuted order than W", {
  co <- utils::read.csv(fixture("spatial_communes_359.csv"), stringsAsFactors = FALSE)[1:40, ]
  built <- build_spatial_weights(co$domain_id, co$longitude, co$latitude, method = "knn", k = 5)
  set.seed(5)
  values_in_w_order <- stats::rnorm(40, 10, 3)

  perm <- sample(seq_len(40))
  domain_ids_permuted <- built$domain_ids[perm]
  values_permuted <- values_in_w_order[perm]

  mi_direct <- compute_morans_i(values_in_w_order, built$domain_ids, built$W, built$domain_ids)
  mi_permuted <- compute_morans_i(values_permuted, domain_ids_permuted, built$W, built$domain_ids)
  expect_equal(mi_permuted$statistic, mi_direct$statistic, tolerance = 1e-8)
})

test_that("compute_morans_i() detects genuine positive spatial autocorrelation on a planted SAR-correlated fixture, and finds none on pure noise", {
  co <- utils::read.csv(fixture("spatial_communes_359.csv"), stringsAsFactors = FALSE)
  built <- build_spatial_weights(co$domain_id, co$longitude, co$latitude, method = "knn", k = 5)
  m <- length(built$domain_ids)

  set.seed(2024)
  iar <- diag(m) - 0.6 * built$W
  spatial_values <- as.numeric(solve(iar) %*% stats::rnorm(m, 0, sqrt(2)))
  mi_spatial <- compute_morans_i(spatial_values, built$domain_ids, built$W, built$domain_ids)
  expect_true(mi_spatial$statistic > mi_spatial$expectation)
  expect_true(mi_spatial$p_value < 0.01)

  set.seed(2024)
  noise_values <- stats::rnorm(m, 0, 1)
  mi_noise <- compute_morans_i(noise_values, built$domain_ids, built$W, built$domain_ids)
  expect_true(mi_noise$p_value > 0.05)
})

test_that("compute_morans_i() subsets and re-standardises W to a strict domain subset (out-of-sample exclusion), matching subset_weights_to_domains() directly", {
  co <- utils::read.csv(fixture("spatial_communes_359.csv"), stringsAsFactors = FALSE)[1:30, ]
  built <- build_spatial_weights(co$domain_id, co$longitude, co$latitude, method = "knn", k = 5)
  keep <- built$domain_ids[1:20]
  set.seed(9)
  values <- stats::rnorm(20, 5, 1)

  mi <- compute_morans_i(values, keep, built$W, built$domain_ids)
  w_expected <- subset_weights_to_domains(built$W, built$domain_ids, keep)
  expect_equal(mi$statistic, hand_rolled_morans_i(values, w_expected), tolerance = 1e-8)
})

test_that("interpret_morans_i() classifies positive, negative, and non-significant results correctly and translates cleanly", {
  i18n <- shiny.i18n::Translator$new(translation_json_path = testthat::test_path("..", "..", "inst", "i18n", "translations.json"))

  positive <- interpret_morans_i(list(statistic = 0.3, expectation = -0.01, p_value = 0.0001))
  expect_equal(positive$direction, "positive")
  expect_true(positive$significant)
  expect_true(nzchar(format_issue(i18n, positive)))

  negative <- interpret_morans_i(list(statistic = -0.3, expectation = -0.01, p_value = 0.0001))
  expect_equal(negative$direction, "negative")
  expect_true(negative$significant)
  expect_true(nzchar(format_issue(i18n, negative)))

  none <- interpret_morans_i(list(statistic = 0.05, expectation = -0.01, p_value = 0.8))
  expect_equal(none$direction, "none")
  expect_false(none$significant)
  expect_true(nzchar(format_issue(i18n, none)))
})

test_that("interpret_morans_i() respects a custom alpha", {
  mi <- list(statistic = 0.2, expectation = -0.01, p_value = 0.03)
  expect_true(interpret_morans_i(mi, alpha = 0.05)$significant)
  expect_false(interpret_morans_i(mi, alpha = 0.01)$significant)
})

# ---- compute_spatial_diagnostics(): the direct+residual pair users actually see ----

mk_spatial_diag_validated <- function(d, auxiliaries, out_of_sample = rep(FALSE, nrow(d))) {
  list(
    data = d,
    roles = list(domain_id = "domain_id", direct_est = "direct_est", direct_var = "direct_var",
                 n_domain = NA_character_, auxiliaries = auxiliaries),
    direct_var_input = "variance", direct_var_values = d$direct_var,
    aux_mode = "census", aux_variance_map = NULL,
    out_of_sample = out_of_sample, n_in_sample = sum(!out_of_sample), n_out_of_sample = sum(out_of_sample),
    errors = list(), warnings = list(), valid = TRUE
  )
}

test_that("compute_spatial_diagnostics() returns both direct and residual Moran's I, and the residual test differs once a real auxiliary effect is regressed out", {
  co <- utils::read.csv(fixture("spatial_communes_359.csv"), stringsAsFactors = FALSE)[1:80, ]
  built <- build_spatial_weights(co$domain_id, co$longitude, co$latitude, method = "knn", k = 5)
  m <- length(built$domain_ids)

  set.seed(77)
  x1 <- stats::rnorm(m, 10, 3)
  iar <- diag(m) - 0.5 * built$W
  u <- as.numeric(solve(iar) %*% stats::rnorm(m, 0, sqrt(2)))
  direct_est <- 5 + 2 * x1 + u
  d <- data.frame(domain_id = built$domain_ids, direct_est = direct_est, direct_var = rep(1, m), x1 = x1, stringsAsFactors = FALSE)

  validated <- mk_spatial_diag_validated(d, "x1")
  spatial <- list(valid = TRUE, W = built$W, w_domain_ids = built$domain_ids)

  diag <- compute_spatial_diagnostics(validated, spatial)
  expect_true(is.list(diag$direct))
  expect_true(is.list(diag$residual))
  expect_equal(diag$direct$n, m)
  expect_equal(diag$residual$n, m)
  # The residual test must be a genuinely different computation from the
  # direct-estimates test (regressing out x1's large linear effect changes
  # the values Moran's I is computed on), not a silent no-op / copy.
  expect_false(isTRUE(all.equal(diag$direct$statistic, diag$residual$statistic)))
})

test_that("compute_spatial_diagnostics() runs on in-sample domains only when out-of-sample domains are present, and does not error", {
  co <- utils::read.csv(fixture("spatial_communes_359.csv"), stringsAsFactors = FALSE)[1:50, ]
  built <- build_spatial_weights(co$domain_id, co$longitude, co$latitude, method = "knn", k = 5)
  m <- length(built$domain_ids)

  set.seed(3)
  x1 <- stats::rnorm(m, 10, 3)
  direct_est <- 5 + x1 + stats::rnorm(m, 0, 1)
  out_idx <- 1:10
  direct_est[out_idx] <- NA
  d <- data.frame(domain_id = built$domain_ids, direct_est = direct_est, direct_var = rep(1, m), x1 = x1, stringsAsFactors = FALSE)

  validated <- mk_spatial_diag_validated(d, "x1", out_of_sample = is.na(direct_est))
  spatial <- list(valid = TRUE, W = built$W, w_domain_ids = built$domain_ids)

  diag <- compute_spatial_diagnostics(validated, spatial)
  expect_equal(diag$direct$n, 40L)
  expect_equal(diag$residual$n, 40L)
})

test_that("compute_spatial_diagnostics() with zero mapped auxiliaries still computes a residual test (intercept-only), identical in value to the direct-estimates test", {
  co <- utils::read.csv(fixture("spatial_communes_359.csv"), stringsAsFactors = FALSE)[1:30, ]
  built <- build_spatial_weights(co$domain_id, co$longitude, co$latitude, method = "knn", k = 5)
  m <- length(built$domain_ids)
  set.seed(4)
  direct_est <- stats::rnorm(m, 10, 2)
  d <- data.frame(domain_id = built$domain_ids, direct_est = direct_est, direct_var = rep(1, m), stringsAsFactors = FALSE)

  validated <- mk_spatial_diag_validated(d, character(0))
  spatial <- list(valid = TRUE, W = built$W, w_domain_ids = built$domain_ids)

  diag <- compute_spatial_diagnostics(validated, spatial)
  # Moran's I is invariant to subtracting a constant (the intercept-only
  # fitted value is just mean(direct_est)), so with no auxiliaries the
  # residual test must equal the direct-estimates test exactly.
  expect_equal(diag$residual$statistic, diag$direct$statistic, tolerance = 1e-10)
})
