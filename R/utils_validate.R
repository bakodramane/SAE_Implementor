#' Render one issue object as translated, interpolated text
#'
#' Shared by every module that displays a validation or parse issue
#' (`list(key, params, ...)`, as produced throughout this file and
#' `R/utils_parse.R`): translates `key` via `i18n$t()`, then `sprintf()`s
#' `params` into the translated template. Kept as one function so every
#' caller renders issues identically.
#'
#' @param i18n A `shiny.i18n::Translator`.
#' @param issue A list with `key` (character, an `sprintf()` template) and
#'   `params` (list of values to interpolate, in order).
#' @return Character scalar: the translated, interpolated message.
format_issue <- function(i18n, issue) {
  do.call(sprintf, c(list(i18n$t(issue$key)), issue$params))
}

#' Validation and mapping thresholds
#'
#' Single configuration object for the magic numbers used across this file,
#' per CLAUDE.md section A12 ("no hard-coded... thresholds -- thresholds
#' live in a single configuration object").
#'
#' @format A list with `min_domains_low`/`min_domains_high` (the "roughly
#'   15-20" in-sample domain count below which section A4 requires a
#'   stability warning), `collinearity_threshold` (absolute pairwise
#'   correlation above which two auxiliaries are treated as near-perfectly
#'   collinear), and `variance_snr_threshold` (the signal-to-noise ratio --
#'   mean sampling variance divided by between-domain variance, per section
#'   A6 -- above which an auxiliary's measurement error is judged
#'   implausibly large).
sae_validation_config <- list(
  min_domains_low = 15L,
  min_domains_high = 20L,
  collinearity_threshold = 0.995,
  variance_snr_threshold = 1.0
)

#' Guess column roles from header names
#'
#' Sensible automatic guesses per CLAUDE.md section A4 -- never authoritative,
#' always presented to the user for override in the column-mapping view.
#' Tries an exact (punctuation/case-insensitive) match against each role's
#' candidate names first, across all roles, before falling back to substring
#' matching; a column already guessed for one role is not guessed again for
#' another.
#'
#' @param col_names Character vector of the uploaded file's column headers.
#' @return A list with `domain_id`, `direct_est`, `direct_var`, `n_domain`,
#'   each either one of `col_names` or `NA_character_` if no guess was found.
guess_column_roles <- function(col_names) {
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
    domain_id = find_first(c("domainid", "domain", "areaid", "area", "region", "id"), c("domain", "area", "region")),
    direct_est = find_first(c("directest", "directestimate", "estimate", "mean", "y"), c("estimate", "directest")),
    direct_var = find_first(c("directvar", "vardir", "variance", "var", "stderr", "se"), c("variance", "stderr")),
    n_domain = find_first(c("ndomain", "samplesize", "nobs", "n"), c("samplesize"))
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

#' Guess an auxiliary's paired sampling-variance column
#'
#' Tries the naming convention `var_<auxiliary>` (and common case/ordering
#' variants, matching `emdi`'s own example datasets, e.g. `Var_Cash`). This
#' is only ever a pre-fill suggestion: CLAUDE.md section A4 requires the
#' pairing to be explicit, never guessed silently -- the caller must still
#' present it to the user for confirmation via [mod_method_ui()].
#'
#' @param aux_name Character scalar, the auxiliary's column name.
#' @param col_names Character vector of all available column headers.
#' @return A single column name, or `NA_character_` if no candidate matched.
guess_variance_pairing <- function(aux_name, col_names) {
  candidates <- c(
    paste0("var_", aux_name), paste0("Var_", aux_name), paste0("VAR_", aux_name),
    paste0(aux_name, "_var"), paste0(aux_name, "_variance"),
    paste0("var", aux_name), paste0("Var", aux_name)
  )
  hit <- which(col_names %in% candidates)
  if (length(hit) > 0) return(col_names[hit[1]])

  norm_cols <- tolower(col_names)
  norm_candidates <- unique(tolower(candidates))
  hit <- which(norm_cols %in% norm_candidates)
  if (length(hit) > 0) return(col_names[hit[1]])

  NA_character_
}

#' Apply the variance-or-standard-error transformation
#'
#' @param direct_var_raw Numeric vector as supplied by the user.
#' @param direct_var_input Character, `"variance"` or `"se"`.
#' @return Numeric vector: `direct_var_raw` unchanged if `"variance"`,
#'   squared if `"se"`.
square_if_se <- function(direct_var_raw, direct_var_input) {
  if (identical(direct_var_input, "se")) direct_var_raw^2 else direct_var_raw
}

# ---- individual validation rules (CLAUDE.md section A4) --------------------
# Each returns a list of zero or more issue objects:
#   list(rule, severity ("error"/"warning"), key (i18n template), params
#   (values to sprintf() into the translated template, in order)).

check_duplicate_domain_id <- function(domain_ids) {
  dupes <- unique(domain_ids[duplicated(domain_ids)])
  if (length(dupes) == 0) return(list())
  list(list(
    rule = "duplicate_domain_id", severity = "error",
    key = "Duplicate domain identifier(s) found: %s. Each domain_id must be unique.",
    params = list(paste(dupes, collapse = ", "))
  ))
}

check_direct_var_positive <- function(direct_var_raw, domain_ids, out_of_sample) {
  in_sample_idx <- which(!out_of_sample)
  bad <- in_sample_idx[is.na(direct_var_raw[in_sample_idx]) | direct_var_raw[in_sample_idx] <= 0]
  if (length(bad) == 0) return(list())
  list(list(
    rule = "direct_var_nonpositive", severity = "error",
    key = "The sampling variance (or standard error) is missing or not strictly positive for %d in-sample domain(s): %s.",
    params = list(length(bad), paste(domain_ids[bad], collapse = ", "))
  ))
}

check_numeric_column <- function(raw_values, col_name) {
  chr <- as.character(raw_values)
  is_blank <- is.na(chr) | trimws(chr) == ""
  num <- suppressWarnings(as.numeric(chr))
  bad <- which(!is_blank & is.na(num))
  if (length(bad) == 0) return(list())
  examples <- paste(utils::head(chr[bad], 5), collapse = ", ")
  list(list(
    rule = "non_numeric_value", severity = "error",
    key = "Column \"%s\" was assigned a numeric role but contains %d non-numeric value(s), for example: %s.",
    params = list(col_name, length(bad), examples)
  ))
}

check_aux_missing_out_of_sample <- function(aux_values, aux_name, domain_ids, out_of_sample) {
  oos_idx <- which(out_of_sample)
  if (length(oos_idx) == 0) return(list())
  chr <- as.character(aux_values[oos_idx])
  missing <- oos_idx[is.na(chr) | trimws(chr) == ""]
  if (length(missing) == 0) return(list())
  list(list(
    rule = "aux_missing_out_of_sample", severity = "error",
    key = "Auxiliary \"%s\" is missing values for %d out-of-sample domain(s): %s. Auxiliaries must be present for every domain, including those without a direct estimate.",
    params = list(aux_name, length(missing), paste(domain_ids[missing], collapse = ", "))
  ))
}

check_collinearity <- function(data, aux_names, in_sample_idx, threshold) {
  if (length(aux_names) < 2) return(list())
  issues <- list()
  combos <- utils::combn(aux_names, 2, simplify = FALSE)
  for (pair in combos) {
    x <- suppressWarnings(as.numeric(data[[pair[1]]][in_sample_idx]))
    y <- suppressWarnings(as.numeric(data[[pair[2]]][in_sample_idx]))
    ok <- !is.na(x) & !is.na(y)
    if (sum(ok) < 3) next
    r <- suppressWarnings(stats::cor(x[ok], y[ok]))
    if (!is.na(r) && abs(r) >= threshold) {
      issues[[length(issues) + 1]] <- list(
        rule = "collinear_auxiliaries", severity = "error",
        key = "Auxiliaries \"%s\" and \"%s\" are perfectly or near-perfectly collinear (correlation = %.3f). Remove one before proceeding.",
        params = list(pair[1], pair[2], r)
      )
    }
  }
  issues
}

check_min_domains <- function(n_in_sample, config) {
  if (n_in_sample >= config$min_domains_high) return(list())
  list(list(
    rule = "few_domains", severity = "warning",
    key = "Only %d in-sample domain(s) were found. Small area estimates become unstable with fewer than about %d-%d domains; treat results with caution.",
    params = list(n_in_sample, config$min_domains_low, config$min_domains_high)
  ))
}

check_me_pairing <- function(auxiliaries, aux_variance_map) {
  issues <- list()
  for (aux in auxiliaries) {
    paired <- if (is.null(aux_variance_map)) NA_character_ else aux_variance_map[[aux]]
    if (is.null(paired) || is.na(paired) || !nzchar(paired)) {
      issues[[length(issues) + 1]] <- list(
        rule = "me_unpaired_auxiliary", severity = "error",
        key = "Auxiliary \"%s\" is used in survey (measurement-error) mode but has no paired sampling-variance column assigned. Assign one before proceeding.",
        params = list(aux)
      )
    }
  }
  issues
}

check_aux_variance_plausibility <- function(aux_values, aux_var_values, aux_name, var_col_name, config) {
  issues <- list()
  av <- suppressWarnings(as.numeric(as.character(aux_var_values)))

  neg <- which(!is.na(av) & av < 0)
  if (length(neg) > 0) {
    issues[[length(issues) + 1]] <- list(
      rule = "aux_variance_negative", severity = "error",
      key = "Column \"%s\" contains %d negative sampling-variance value(s) for auxiliary \"%s\"; sampling variances cannot be negative.",
      params = list(var_col_name, length(neg), aux_name)
    )
  }

  x <- suppressWarnings(as.numeric(as.character(aux_values)))
  ok <- !is.na(x) & !is.na(av) & av >= 0
  if (sum(ok) >= 3) {
    between_var <- stats::var(x[ok])
    mean_sampling_var <- mean(av[ok])
    if (between_var > 0) {
      ratio <- mean_sampling_var / between_var
      if (ratio > config$variance_snr_threshold) {
        issues[[length(issues) + 1]] <- list(
          rule = "aux_variance_implausible", severity = "error",
          key = "The average sampling variance in column \"%s\" (%.3g) is implausibly large relative to auxiliary \"%s\"'s own variance across domains (%.3g) -- it is %.0f%% of the auxiliary's total variance. Check the column mapping.",
          params = list(var_col_name, mean_sampling_var, aux_name, between_var, ratio * 100)
        )
      }
    }
  }
  issues
}

#' Validate a prepared area-level CSV against the data contract
#'
#' Runs every rule in CLAUDE.md section A4 and returns the validated data
#' object consumed by later phases: the parsed data unchanged, the resolved
#' role mapping, the already variance/SE-transformed `direct_var` values,
#' the out-of-sample flag per row, and every error and warning found, each
#' as an untranslated template (`key`) plus the `params` to interpolate
#' into it via `sprintf()` after translation -- so the same issue list
#' renders correctly in either language.
#'
#' Assumes the required roles (`domain_id`, `direct_est`, `direct_var`) are
#' already resolved (non-`NA`) by the calling column-mapping UI; this is an
#' internal precondition; see CLAUDE.md's "only validate at system
#' boundaries" convention in the project's general engineering guidance.
#'
#' @param data Data frame as returned by [parse_csv()].
#' @param roles List with `domain_id`, `direct_est`, `direct_var` (character
#'   column names), `n_domain` (column name or `NA`), and `auxiliaries`
#'   (character vector, possibly empty).
#' @param direct_var_input Character, `"variance"` or `"se"`.
#' @param aux_mode Character, `"census"` or `"survey"`.
#' @param aux_variance_map Named list, auxiliary column name to paired
#'   sampling-variance column name. Required (non-`NULL`) when
#'   `aux_mode == "survey"`; ignored otherwise.
#' @param config List as [sae_validation_config].
#' @return A list: `data`, `roles`, `direct_var_input`, `direct_var_values`,
#'   `aux_mode`, `aux_variance_map`, `out_of_sample`, `n_in_sample`,
#'   `n_out_of_sample`, `errors`, `warnings`, `valid`.
validate_data <- function(data, roles, direct_var_input = "variance", aux_mode = "census",
                          aux_variance_map = NULL, config = sae_validation_config) {
  stopifnot(
    is.data.frame(data),
    !is.na(roles$domain_id), !is.na(roles$direct_est), !is.na(roles$direct_var)
  )

  domain_ids <- as.character(data[[roles$domain_id]])
  direct_est_num <- suppressWarnings(as.numeric(as.character(data[[roles$direct_est]])))
  out_of_sample <- is.na(direct_est_num)
  n_in_sample <- sum(!out_of_sample)
  n_out_of_sample <- sum(out_of_sample)

  direct_var_raw <- suppressWarnings(as.numeric(as.character(data[[roles$direct_var]])))
  direct_var_values <- square_if_se(direct_var_raw, direct_var_input)

  errors <- list()
  warnings <- list()

  errors <- c(errors, check_duplicate_domain_id(domain_ids))
  errors <- c(errors, check_direct_var_positive(direct_var_raw, domain_ids, out_of_sample))

  numeric_role_cols <- c(roles$direct_est, roles$direct_var, roles$auxiliaries)
  if (!is.null(roles$n_domain) && !is.na(roles$n_domain)) numeric_role_cols <- c(numeric_role_cols, roles$n_domain)
  for (col in numeric_role_cols) {
    errors <- c(errors, check_numeric_column(data[[col]], col))
  }

  for (aux in roles$auxiliaries) {
    errors <- c(errors, check_aux_missing_out_of_sample(data[[aux]], aux, domain_ids, out_of_sample))
  }

  errors <- c(errors, check_collinearity(data, roles$auxiliaries, which(!out_of_sample), config$collinearity_threshold))
  warnings <- c(warnings, check_min_domains(n_in_sample, config))

  if (identical(aux_mode, "survey")) {
    errors <- c(errors, check_me_pairing(roles$auxiliaries, aux_variance_map))
    for (aux in roles$auxiliaries) {
      var_col <- if (is.null(aux_variance_map)) NULL else aux_variance_map[[aux]]
      if (!is.null(var_col) && !is.na(var_col) && nzchar(var_col)) {
        errors <- c(errors, check_numeric_column(data[[var_col]], var_col))
        errors <- c(errors, check_aux_variance_plausibility(data[[aux]], data[[var_col]], aux, var_col, config))
      }
    }
  }

  list(
    data = data,
    roles = roles,
    direct_var_input = direct_var_input,
    direct_var_values = direct_var_values,
    aux_mode = aux_mode,
    aux_variance_map = aux_variance_map,
    out_of_sample = out_of_sample,
    n_in_sample = n_in_sample,
    n_out_of_sample = n_out_of_sample,
    errors = errors,
    warnings = warnings,
    valid = length(errors) == 0
  )
}
