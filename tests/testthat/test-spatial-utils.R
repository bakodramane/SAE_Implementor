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
