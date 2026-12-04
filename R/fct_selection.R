#' Selection configuration
#'
#' Single configuration object for the magic numbers used across the
#' selection engine, per CLAUDE.md section A12.
#'
#' @format A list with `default_criterion`, `criteria` (every criterion
#'   name accepted by [compute_criterion()]), `default_search`, `searches`
#'   (every search strategy [select_auxiliaries()] accepts),
#'   `exhaustive_max_candidates` (the tractability ceiling: above this many
#'   non-forced candidates, exhaustive best-subset search is refused, since
#'   its cost is `2^candidates` full model fits), and
#'   `min_obs_per_parameter` (used to derive the auxiliary-count ceiling
#'   relative to the in-sample domain count).
sae_selection_config <- list(
  default_criterion = "caic",
  criteria = c("caic", "aic", "bic", "kic", "adjr2"),
  default_search = "forward",
  searches = c("forward", "backward", "both", "exhaustive"),
  exhaustive_max_candidates = 10L,
  min_obs_per_parameter = 10L
)

#' The auxiliary-count ceiling for a given in-sample domain count
#'
#' Per CLAUDE.md section A6: "Guard against selecting more auxiliaries
#' than the domain count can support." Uses the common rule-of-thumb of at
#' least `min_obs_per_parameter` in-sample domains per estimated parameter
#' (each auxiliary, plus the intercept and the random-effect variance), so
#' the ceiling falls as domains-per-parameter, not as an arbitrary count.
#'
#' @param n_in_sample Integer.
#' @param config List as [sae_selection_config].
#' @return Integer: the maximum number of auxiliaries the ceiling permits.
auxiliary_ceiling <- function(n_in_sample, config = sae_selection_config) {
  max(1L, floor(n_in_sample / config$min_obs_per_parameter) - 2L)
}

#' Build a validated object restricted to a candidate auxiliary subset
#'
#' The single place that constructs the input [fit_fh_standard()]/
#' [fit_fh_me()] see for one candidate model, so every candidate --
#' whether from a stepwise step or an exhaustive enumeration -- is built
#' identically.
#'
#' @param validated The full validated data object from [validate_data()].
#' @param auxiliaries Character vector, the candidate subset (possibly empty
#'   in standard mode; never empty in survey mode, see [select_auxiliaries()]).
#' @return A validated object identical to `validated` except `roles$auxiliaries`
#'   (and, in survey mode, `aux_variance_map`) restricted to `auxiliaries`.
subset_validated <- function(validated, auxiliaries) {
  v <- validated
  v$roles$auxiliaries <- auxiliaries
  if (identical(validated$aux_mode, "survey") && !is.null(validated$aux_variance_map)) {
    v$aux_variance_map <- validated$aux_variance_map[auxiliaries]
  }
  v
}

#' Fit one candidate model via the Phase 3 estimation registry
#'
#' This is the one place selection ever calls an estimator, and it always
#' goes through [get_estimation_method()] -- the same registered
#' `fit_fh_standard`/`fit_fh_me` functions Phase 3 built and the
#' Estimation view itself uses. There is no separate, cheaper "scoring"
#' path: every candidate, in every search strategy, in both modes, is a
#' genuine call to the real estimator. This is what makes "selection runs
#' within the ME model" true rather than asserted -- there is no code path
#' by which an ME-mode candidate could be scored any other way.
#'
#' @param validated The full validated data object.
#' @param method_key Character, `"fh_standard"`, `"fh_me"`, or (Phase S3)
#'   `"fh_spatial"`.
#' @param auxiliaries Character vector, the candidate subset.
#' @param spatial The validated spatial input from [validate_spatial_input()]
#'   (`R/utils_spatial.R`), required when `method_key == "fh_spatial"` --
#'   [fit_fh_spatial()] itself refuses legibly if it is missing/invalid.
#'   Ignored for every other method, exactly as [fit_fh_spatial()]'s own
#'   extra `spatial` argument is not part of [fit_fh_standard()]/
#'   [fit_fh_me()]'s signature.
#' @return The uniform estimation result (see [build_estimation_result()]).
fit_candidate <- function(validated, method_key, auxiliaries, spatial = NULL) {
  method <- get_estimation_method(method_key)
  v <- subset_validated(validated, auxiliaries)
  if (identical(method_key, "fh_spatial")) {
    return(method$fit(v, spatial = spatial))
  }
  method$fit(v)
}

#' Compute a selection criterion from a fitted candidate
#'
#' `"caic"` -- the default, standing in for CLAUDE.md section A6's
#' "conditional AIC" -- is always computed from the model's own realized,
#' EBLUP-based in-sample residuals (`direct_est - model_est`), using the
#' classical Akaike penalty `n * log(RSS / n) + 2k`. It is computed
#' identically regardless of estimation method, which is what makes a
#' standard-versus-ME comparison of the *same* auxiliary set methodologically
#' coherent (see the note below on why this project does not use `emdi`'s
#' own bootstrap-corrected conditional AIC as the search criterion).
#'
#' `"aic"`, `"bic"`, `"kic"`, `"adjr2"` use `emdi`'s own marginal,
#' likelihood-based `model_select` values when the candidate is a standard
#' or (Phase S3) spatial FH fit (fast, and genuinely `emdi`'s own numbers).
#' For an ME-mode candidate they fall back to the same residual-based
#' family as `"caic"`, using each criterion's own standard penalty, because
#' `emdi` computes no likelihood-based criteria at all for the Ybarra-Lohr
#' model -- verified empirically during Phase 4 development: `method =
#' "me"`'s `model$model_select` contains only `AdjR2`/`FH_R2`, nothing
#' else, since that model is fit by generalised method of moments, not
#' (RE)ML, and so has no likelihood to derive AIC/BIC/KIC from.
#'
#' **The spatial fit's `model_select` has no `KIC`** (verified empirically,
#' Phase S3: `names(model_select)` is `loglike, AIC, BIC, AdjR2, FH_R2` --
#' no `KIC` -- confirmed on both the feasibility spike's simulated data,
#' `docs/spatial-spike/NATIVE-BASELINE.md` D6, and independently on
#' `emdi`'s own `eusilcA` published example during this phase's
#' development). No special case is needed for this: the `native_col %in%
#' names(ms)` guard below already returns `FALSE` for `"kic"` against a
#' spatial fit's `model_select`, so it falls through to the residual-based
#' family automatically, exactly as it does for every ME-mode criterion.
#'
#' **Why not `emdi`'s own bootstrap-corrected conditional AIC
#' (`AICb1`/`AICb2`, from Marhuenda et al. 2014, `fh(..., B = c(k, boot))`)?**
#' Measured directly during Phase 4 development: a single such fit, at
#' `emdi`'s own documented recommendation of `B[2] > 200`, took roughly 27
#' seconds -- and it is only available for the standard model in the first
#' place. Using it as a per-candidate search criterion would make even a
#' modest stepwise search take minutes, an exhaustive search over more than
#' a handful of auxiliaries take hours, and would be entirely unavailable
#' in ME mode regardless. It is not used here for exactly that reason:
#' section A6 requires the search to actually run, within the ME model,
#' across potentially many candidates, with progress feedback implying a
#' bounded few seconds -- not minutes to hours.
#'
#' @param fit_result A converged uniform estimation result.
#' @param criterion Character, one of `sae_selection_config$criteria`.
#' @return Numeric scalar. Lower is better for `"caic"`/`"aic"`/`"bic"`/
#'   `"kic"`; higher is better for `"adjr2"` (see [criterion_is_better()]).
compute_criterion <- function(fit_result, criterion) {
  stopifnot(isTRUE(fit_result$converged))

  if (!identical(criterion, "caic") && fit_result$method %in% c("fh_standard", "fh_spatial")) {
    ms <- fit_result$emdi_fit$model$model_select
    native_col <- switch(criterion, aic = "AIC", bic = "BIC", kic = "KIC", adjr2 = "AdjR2", NA_character_)
    if (!is.na(native_col) && native_col %in% names(ms)) {
      val <- ms[[native_col]][1]
      if (!is.null(val) && !is.na(val)) return(val)
    }
  }

  residual_based_criterion(fit_result, if (identical(criterion, "caic")) "aic" else criterion)
}

#' The residual-based criterion family shared by "caic" and every
#' emdi-unavailable fallback. See [compute_criterion()] for the full
#' rationale.
#'
#' Uses `emdi_fit$model$fitted` -- confirmed empirically (not assumed) to
#' be exactly the **regression** fitted value `X * beta`, restricted to
#' in-sample domains, in the standard, ME, and (Phase S3, re-verified
#' independently on `emdi`'s own `eusilcA` spatial example: `max|fitted -
#' Xb| = 0`) spatial model alike (`fit$model$fitted` matches a by-hand
#' `X %*% coefficients` computation to numerical equality;
#' `fit$model$real_residuals`, despite its name, does not -- it is a
#' different, unidentified quantity and was rejected as a residual source
#' for exactly that reason). This distinction matters: the uniform
#' result's own `estimates$model_est` is the **EBLUP**, a shrinkage blend
#' of the regression prediction and the domain's own direct estimate.
#' Verified empirically during Phase 4 development that using
#' `direct_est - model_est` as the residual is nearly useless for
#' selection whenever `sigmau2` is large relative to `vardir`: the EBLUP
#' then sits so close to the direct estimate, regardless of which
#' auxiliaries are in the model, that every candidate -- including the
#' empty model -- looks almost equally good, silently defeating the
#' entire point of the search. The pure regression residual has no such
#' masking: dropping a genuinely predictive auxiliary visibly worsens it.
#' @keywords internal
residual_based_criterion <- function(fit_result, penalty) {
  fit <- fit_result$emdi_fit
  response_var <- as.character(fit$fixed[[2]])
  combined <- fit$framework$combined_data
  in_sample_rows <- !is.na(combined[[response_var]])
  direct <- as.numeric(combined[[response_var]][in_sample_rows])
  fitted_vals <- as.numeric(fit$model$fitted)
  resid <- direct - fitted_vals

  n <- length(resid)
  rss <- sum(resid^2)
  k <- nrow(fit_result$coefficients) + 1L # +1 for the random-effect variance

  if (identical(penalty, "adjr2")) {
    tss <- sum((direct - mean(direct))^2)
    r2 <- if (tss > 0) 1 - rss / tss else NA_real_
    if (is.na(r2) || n - k - 1 <= 0) return(NA_real_)
    return(1 - (1 - r2) * (n - 1) / (n - k - 1))
  }

  log_term <- if (rss > 0) n * log(rss / n) else -Inf
  switch(penalty,
    aic = log_term + 2 * k,
    bic = log_term + k * log(n),
    kic = log_term + 3 * k,
    stop(sprintf("Unknown criterion penalty '%s'.", penalty), call. = FALSE)
  )
}

#' Whether one criterion value is a strict improvement over another
#'
#' Centralises the min-vs-max direction so every search strategy compares
#' candidates the same way: lower is better for `"caic"`/`"aic"`/`"bic"`/
#' `"kic"`, higher is better for `"adjr2"`.
#'
#' @param new_value,old_value Numeric scalars.
#' @param criterion Character, one of `sae_selection_config$criteria`.
#' @return Logical.
criterion_is_better <- function(new_value, old_value, criterion) {
  if (is.na(new_value) || is.na(old_value)) return(FALSE)
  if (identical(criterion, "adjr2")) new_value > old_value else new_value < old_value
}

#' Signal-to-noise display for each candidate auxiliary in ME mode
#'
#' Per CLAUDE.md section A6: "for each candidate auxiliary, the ratio of
#' its mean sampling variance to its between-domain variance -- the
#' practical signal-to-noise measure that determines whether it is worth
#' including." Computed over in-sample domains only, matching the domains
#' selection and estimation actually use.
#'
#' @param validated The full validated data object; must have
#'   `aux_mode == "survey"`.
#' @return A data frame: `auxiliary`, `mean_sampling_variance`,
#'   `between_domain_variance`, `ratio` (mean sampling variance divided by
#'   between-domain variance; a high ratio means the auxiliary's own
#'   measurement error swamps its genuine between-domain signal).
compute_signal_to_noise <- function(validated) {
  stopifnot(identical(validated$aux_mode, "survey"))
  in_sample <- !validated$out_of_sample
  auxiliaries <- validated$roles$auxiliaries

  rows <- lapply(auxiliaries, function(aux) {
    var_col <- validated$aux_variance_map[[aux]]
    x <- suppressWarnings(as.numeric(as.character(validated$data[[aux]][in_sample])))
    av <- suppressWarnings(as.numeric(as.character(validated$data[[var_col]][in_sample])))
    ok <- !is.na(x) & !is.na(av) & av >= 0
    mean_sampling_var <- if (any(ok)) mean(av[ok]) else NA_real_
    between_domain_var <- if (sum(ok) >= 2) stats::var(x[ok]) else NA_real_
    ratio <- if (!is.na(between_domain_var) && between_domain_var > 0) mean_sampling_var / between_domain_var else NA_real_
    data.frame(
      auxiliary = aux, mean_sampling_variance = mean_sampling_var,
      between_domain_variance = between_domain_var, ratio = ratio,
      stringsAsFactors = FALSE
    )
  })
  do.call(rbind, rows)
}

#' Build one translated issue object for the selection engine
#'
#' Matches the `key`/`params` shape used throughout `R/utils_validate.R`
#' and [estimation_issue()], so [format_issue()] renders selection
#' failures and warnings identically to intake validation and estimation
#' issues.
#'
#' @param rule Character. Machine identifier for the issue.
#' @param severity Character, `"error"` or `"warning"`.
#' @param key Character. i18n translation template.
#' @param params List of values to `sprintf()` into the translated template.
#' @return A list: `rule`, `severity`, `key`, `params`.
selection_issue <- function(rule, severity, key, params = list()) {
  list(rule = rule, severity = severity, key = key, params = params)
}

#' Build the uniform selection result for a refused search
#'
#' @param issue An issue object as [selection_issue()].
#' @return The uniform selection result list, with `converged = FALSE`,
#'   `error` set, and every other field empty/`NULL` as appropriate.
build_selection_error <- function(issue) {
  list(
    method = NA_character_, criterion = NA_character_, search = NA_character_,
    force_include = character(0), force_exclude = character(0),
    auxiliaries = character(0), path = NULL, result = NULL,
    signal_to_noise = NULL, warnings = list(), error = issue, converged = FALSE
  )
}

#' Mark the final row of a selection path
#'
#' The final model is the *last accepted* row: every `run_*` search
#' function marks a candidate row `chosen = TRUE` only when it is actually
#' folded into the running model (the step-0 "start" row is always
#' `chosen = TRUE` as the trivial baseline). The final model is therefore
#' unambiguously the highest-indexed chosen row -- no need to re-match on
#' the auxiliary-set string or the criterion value (which would be
#' fragile: floating-point equality, and `NA` criteria at an unfitted
#' empty ME baseline).
#'
#' @param path A selection-path data frame with a logical `chosen` column.
#' @return `path` with `final` set.
mark_final <- function(path) {
  chosen_idx <- which(path$chosen)
  final_idx <- if (length(chosen_idx) > 0) max(chosen_idx) else which(path$action == "start")
  path$final <- FALSE
  path$final[final_idx] <- TRUE
  path
}

#' Fit the starting candidate for a stepwise search, or skip it
#'
#' In ME mode, a zero-auxiliary candidate cannot be fit at all (`fh_me()`'s
#' formula would be `Mean ~ ` with an empty right-hand side, and there is
#' no `Ci` correction to apply with no auxiliaries) -- so when the
#' starting set (force-included auxiliaries only) is empty under
#' `method_key == "fh_me"`, this deliberately returns `NULL`/`NA` rather
#' than attempting an invalid fit. [run_forward()] and [run_both()] treat
#' an `NA` starting criterion as "any candidate is an improvement", so the
#' search still proceeds correctly to its first genuinely fittable model.
#'
#' @param spatial The validated spatial input, required when `method_key ==
#'   "fh_spatial"`; see [fit_candidate()].
#' @return A list: `result` (or `NULL`), `value` (criterion, or `NA_real_`).
fit_start <- function(validated, method_key, base, criterion, spatial = NULL) {
  if (length(base) == 0 && identical(method_key, "fh_me")) {
    return(list(result = NULL, value = NA_real_))
  }
  result <- fit_candidate(validated, method_key, base, spatial)
  value <- if (isTRUE(result$converged)) compute_criterion(result, criterion) else NA_real_
  list(result = result, value = value)
}

#' Forward selection
#'
#' Starts from `base` (the force-included auxiliaries; possibly empty in
#' standard mode) and repeatedly adds whichever remaining candidate most
#' improves the criterion, stopping when no addition improves on the
#' current model. Every addition considered at every step is genuinely
#' refit via [fit_candidate()] -- there is no shortcut scoring path -- so
#' this is what "selection runs within the ME model" means literally for
#' the forward strategy.
#'
#' @param validated The full validated data object.
#' @param method_key Character, `"fh_standard"` or `"fh_me"`.
#' @param criterion Character, one of `sae_selection_config$criteria`.
#' @param base Character vector, force-included auxiliaries (always kept).
#' @param candidates Character vector, free auxiliaries available to add.
#' @param config List as [sae_selection_config] (unused directly, kept for
#'   a uniform search-function signature).
#' @param progress_callback Optional `function(current, total)`.
#' @param spatial The validated spatial input, required when `method_key ==
#'   "fh_spatial"`; see [fit_candidate()].
#' @return A list: `path` (data frame), `auxiliaries` (final set),
#'   `result` (the final model's fit result, or `NULL` if `auxiliaries` is
#'   empty and unfittable).
run_forward <- function(validated, method_key, criterion, base, candidates, config, progress_callback = NULL, spatial = NULL) {
  current <- base
  start <- fit_start(validated, method_key, current, criterion, spatial)
  current_value <- start$value
  current_result <- start$result

  path <- list(data.frame(
    step = 0L, action = "start", variable = NA_character_,
    auxiliaries = paste(sort(current), collapse = ", "), criterion = current_value,
    chosen = TRUE, final = FALSE, stringsAsFactors = FALSE
  ))

  remaining <- setdiff(candidates, current)
  total <- length(remaining)
  done <- 0L
  step <- 0L

  while (length(remaining) > 0) {
    step <- step + 1L
    step_rows <- vector("list", length(remaining))
    best_var <- NULL
    best_value <- NA_real_
    best_result <- NULL

    for (i in seq_along(remaining)) {
      var <- remaining[i]
      trial <- union(current, var)
      result <- fit_candidate(validated, method_key, trial, spatial)
      done <- done + 1L
      if (!is.null(progress_callback)) progress_callback(done, total)
      val <- if (isTRUE(result$converged)) compute_criterion(result, criterion) else NA_real_
      step_rows[[i]] <- data.frame(
        step = step, action = "add", variable = var,
        auxiliaries = paste(sort(trial), collapse = ", "), criterion = val,
        chosen = FALSE, final = FALSE, stringsAsFactors = FALSE
      )
      if (!is.na(val) && (is.na(best_value) || criterion_is_better(val, best_value, criterion))) {
        best_var <- var
        best_value <- val
        best_result <- result
      }
    }
    step_df <- do.call(rbind, step_rows)

    accept <- !is.null(best_var) && (is.na(current_value) || criterion_is_better(best_value, current_value, criterion))
    if (!accept) {
      path[[length(path) + 1]] <- step_df
      break
    }
    step_df$chosen[step_df$variable == best_var] <- TRUE
    path[[length(path) + 1]] <- step_df
    current <- union(current, best_var)
    current_value <- best_value
    current_result <- best_result
    remaining <- setdiff(remaining, best_var)
  }

  full_path <- mark_final(do.call(rbind, path))
  list(path = full_path, auxiliaries = current, result = current_result)
}

#' Backward elimination
#'
#' Starts from every candidate plus `base` and repeatedly removes whichever
#' removable auxiliary most improves the criterion, never removing a
#' force-included auxiliary, and (in ME mode) never removing the last
#' remaining auxiliary, since an empty ME candidate cannot be fit. Stops
#' when no removal improves on the current model.
#'
#' @inheritParams run_forward
#' @return As [run_forward()].
run_backward <- function(validated, method_key, criterion, base, candidates, config, progress_callback = NULL, spatial = NULL) {
  current <- union(base, candidates)
  current_result <- fit_candidate(validated, method_key, current, spatial)
  current_value <- if (isTRUE(current_result$converged)) compute_criterion(current_result, criterion) else NA_real_

  path <- list(data.frame(
    step = 0L, action = "start", variable = NA_character_,
    auxiliaries = paste(sort(current), collapse = ", "), criterion = current_value,
    chosen = TRUE, final = FALSE, stringsAsFactors = FALSE
  ))

  removable <- setdiff(current, base)
  total <- length(removable)
  done <- 0L
  step <- 0L

  while (length(removable) > 0) {
    if (identical(method_key, "fh_me") && length(current) <= 1) break
    step <- step + 1L
    step_rows <- list()
    best_var <- NULL
    best_value <- NA_real_
    best_result <- NULL

    for (var in removable) {
      trial <- setdiff(current, var)
      if (identical(method_key, "fh_me") && length(trial) == 0) next
      result <- fit_candidate(validated, method_key, trial, spatial)
      done <- done + 1L
      if (!is.null(progress_callback)) progress_callback(done, total)
      val <- if (isTRUE(result$converged)) compute_criterion(result, criterion) else NA_real_
      step_rows[[length(step_rows) + 1]] <- data.frame(
        step = step, action = "remove", variable = var,
        auxiliaries = paste(sort(trial), collapse = ", "), criterion = val,
        chosen = FALSE, final = FALSE, stringsAsFactors = FALSE
      )
      if (!is.na(val) && (is.na(best_value) || criterion_is_better(val, best_value, criterion))) {
        best_var <- var
        best_value <- val
        best_result <- result
      }
    }
    if (length(step_rows) == 0) break
    step_df <- do.call(rbind, step_rows)

    accept <- !is.null(best_var) && !is.na(current_value) && criterion_is_better(best_value, current_value, criterion)
    if (!accept) {
      path[[length(path) + 1]] <- step_df
      break
    }
    step_df$chosen[step_df$variable == best_var] <- TRUE
    path[[length(path) + 1]] <- step_df
    current <- setdiff(current, best_var)
    current_value <- best_value
    current_result <- best_result
    removable <- setdiff(removable, best_var)
  }

  full_path <- mark_final(do.call(rbind, path))
  list(path = full_path, auxiliaries = current, result = current_result)
}

#' Bidirectional ("both") stepwise selection
#'
#' At each step considers both adding any free candidate and removing any
#' non-force-included auxiliary currently in the model, takes whichever
#' single move most improves the criterion (add or remove), and stops
#' when neither improves. Never removes down to an empty set in ME mode.
#'
#' @inheritParams run_forward
#' @return As [run_forward()].
run_both <- function(validated, method_key, criterion, base, candidates, config, progress_callback = NULL, spatial = NULL) {
  current <- base
  out_pool <- candidates
  start <- fit_start(validated, method_key, current, criterion, spatial)
  current_value <- start$value
  current_result <- start$result

  path <- list(data.frame(
    step = 0L, action = "start", variable = NA_character_,
    auxiliaries = paste(sort(current), collapse = ", "), criterion = current_value,
    chosen = TRUE, final = FALSE, stringsAsFactors = FALSE
  ))

  step <- 0L
  done <- 0L

  repeat {
    movable_add <- out_pool
    movable_remove <- setdiff(current, base)
    if (identical(method_key, "fh_me") && length(current) <= 1) movable_remove <- character(0)
    if (length(movable_add) == 0 && length(movable_remove) == 0) break

    step <- step + 1L
    step_rows <- list()
    best_move <- NULL
    best_var <- NULL
    best_value <- NA_real_
    best_result <- NULL

    for (var in movable_add) {
      trial <- union(current, var)
      result <- fit_candidate(validated, method_key, trial, spatial)
      done <- done + 1L
      if (!is.null(progress_callback)) progress_callback(done, NA_integer_)
      val <- if (isTRUE(result$converged)) compute_criterion(result, criterion) else NA_real_
      step_rows[[length(step_rows) + 1]] <- data.frame(
        step = step, action = "add", variable = var,
        auxiliaries = paste(sort(trial), collapse = ", "), criterion = val,
        chosen = FALSE, final = FALSE, stringsAsFactors = FALSE
      )
      if (!is.na(val) && (is.na(best_value) || criterion_is_better(val, best_value, criterion))) {
        best_move <- "add"
        best_var <- var
        best_value <- val
        best_result <- result
      }
    }
    for (var in movable_remove) {
      trial <- setdiff(current, var)
      if (identical(method_key, "fh_me") && length(trial) == 0) next
      result <- fit_candidate(validated, method_key, trial, spatial)
      done <- done + 1L
      if (!is.null(progress_callback)) progress_callback(done, NA_integer_)
      val <- if (isTRUE(result$converged)) compute_criterion(result, criterion) else NA_real_
      step_rows[[length(step_rows) + 1]] <- data.frame(
        step = step, action = "remove", variable = var,
        auxiliaries = paste(sort(trial), collapse = ", "), criterion = val,
        chosen = FALSE, final = FALSE, stringsAsFactors = FALSE
      )
      if (!is.na(val) && (is.na(best_value) || criterion_is_better(val, best_value, criterion))) {
        best_move <- "remove"
        best_var <- var
        best_value <- val
        best_result <- result
      }
    }

    step_df <- do.call(rbind, step_rows)
    accept <- !is.null(best_var) && (is.na(current_value) || criterion_is_better(best_value, current_value, criterion))
    if (!accept) {
      path[[length(path) + 1]] <- step_df
      break
    }
    step_df$chosen[step_df$variable == best_var & step_df$action == best_move] <- TRUE
    path[[length(path) + 1]] <- step_df
    if (identical(best_move, "add")) {
      current <- union(current, best_var)
      out_pool <- setdiff(out_pool, best_var)
    } else {
      current <- setdiff(current, best_var)
    }
    current_value <- best_value
    current_result <- best_result
  }

  full_path <- mark_final(do.call(rbind, path))
  list(path = full_path, auxiliaries = current, result = current_result)
}

#' Exhaustive best-subset search
#'
#' Enumerates every subset of `candidates` (always adding `base` on top),
#' fits each one genuinely via [fit_candidate()], and picks the subset
#' with the best criterion. Refused by [select_auxiliaries()] before this
#' is ever called when `length(candidates)` exceeds
#' `config$exhaustive_max_candidates`, since the cost is `2^length(candidates)`
#' full model fits.
#'
#' @inheritParams run_forward
#' @return As [run_forward()], with every row's `step` set to `1` (every
#'   candidate subset is one flat, simultaneous decision, not a sequence
#'   of single-variable moves) and `action = "consider"`.
run_exhaustive <- function(validated, method_key, criterion, base, candidates, config, progress_callback = NULL, spatial = NULL) {
  sizes <- 0:length(candidates)
  subset_list <- unlist(lapply(sizes, function(k) utils::combn(candidates, k, simplify = FALSE)), recursive = FALSE)
  total <- length(subset_list)

  rows <- vector("list", total)
  best_idx <- NA_integer_
  best_value <- NA_real_
  best_result <- NULL
  best_set <- base

  for (i in seq_along(subset_list)) {
    full_set <- union(base, subset_list[[i]])
    if (!is.null(progress_callback)) progress_callback(i, total)

    if (length(full_set) == 0 && identical(method_key, "fh_me")) {
      rows[[i]] <- data.frame(
        step = 1L, action = "consider", variable = NA_character_,
        auxiliaries = paste(sort(full_set), collapse = ", "), criterion = NA_real_,
        chosen = FALSE, final = FALSE, stringsAsFactors = FALSE
      )
      next
    }

    result <- fit_candidate(validated, method_key, full_set, spatial)
    val <- if (isTRUE(result$converged)) compute_criterion(result, criterion) else NA_real_
    rows[[i]] <- data.frame(
      step = 1L, action = "consider", variable = NA_character_,
      auxiliaries = paste(sort(full_set), collapse = ", "), criterion = val,
      chosen = FALSE, final = FALSE, stringsAsFactors = FALSE
    )
    if (!is.na(val) && (is.na(best_value) || criterion_is_better(val, best_value, criterion))) {
      best_idx <- i
      best_value <- val
      best_result <- result
      best_set <- full_set
    }
  }

  full_path <- do.call(rbind, rows)
  if (!is.na(best_idx)) {
    full_path$chosen[best_idx] <- TRUE
    full_path$final[best_idx] <- TRUE
  }
  list(path = full_path, auxiliaries = best_set, result = best_result)
}

.selection_runners <- list(
  forward = run_forward, backward = run_backward, both = run_both, exhaustive = run_exhaustive
)

#' Select auxiliaries for one estimation method
#'
#' The single entry point for CLAUDE.md section A6's automatic auxiliary
#' selection. Validates `criterion`/`search`, resolves force-include/
#' force-exclude against the mapped auxiliaries, applies the exhaustive-
#' search tractability ceiling and the auxiliary-count-versus-domain-count
#' ceiling (warning only -- it does not block the search, since a trainee
#' may deliberately want to see what happens beyond it), dispatches to the
#' matching search strategy, and (in survey mode) attaches the
#' signal-to-noise table for every mapped auxiliary.
#'
#' @param validated The full validated data object from [validate_data()].
#' @param method_key Character, `"fh_standard"`, `"fh_me"`, or (Phase S3)
#'   `"fh_spatial"`. Determines which registered estimator every candidate
#'   is genuinely refit with -- "selection runs within the spatial model"
#'   means literally this: every candidate in every search strategy is a
#'   genuine `fit_fh_spatial()` call, exactly as Phase 4 established for
#'   `"fh_me"`.
#' @param criterion Character, one of `sae_selection_config$criteria`.
#' @param search Character, one of `sae_selection_config$searches`.
#' @param force_include,force_exclude Character vectors of auxiliary names.
#' @param progress_callback Optional `function(current, total)`.
#' @param config List as [sae_selection_config].
#' @param spatial The validated spatial input from
#'   [validate_spatial_input()] (`R/utils_spatial.R`), required when
#'   `method_key == "fh_spatial"`; ignored otherwise.
#' @return A list: `method`, `criterion`, `search`, `force_include`,
#'   `force_exclude`, `auxiliaries` (the final selected subset), `path`
#'   (the structured selection-path data frame), `result` (the final
#'   model's uniform estimation result), `signal_to_noise` (`NULL` outside
#'   census mode), `warnings`, `error` (`NULL` on success), `converged`.
select_auxiliaries <- function(validated, method_key,
                               criterion = sae_selection_config$default_criterion,
                               search = sae_selection_config$default_search,
                               force_include = character(0), force_exclude = character(0),
                               progress_callback = NULL, config = sae_selection_config,
                               spatial = NULL) {
  stopifnot(criterion %in% config$criteria, search %in% config$searches)

  all_auxiliaries <- validated$roles$auxiliaries
  force_include <- intersect(force_include, all_auxiliaries)
  force_exclude <- intersect(force_exclude, all_auxiliaries)

  conflict <- intersect(force_include, force_exclude)
  if (length(conflict) > 0) {
    return(build_selection_error(selection_issue(
      rule = "selection_force_conflict", severity = "error",
      key = "Auxiliary/auxiliaries %s cannot be both force-included and force-excluded at the same time.",
      params = list(paste(conflict, collapse = ", "))
    )))
  }

  candidates <- setdiff(all_auxiliaries, union(force_include, force_exclude))

  warning_list <- list()
  n_possible_max <- length(union(force_include, candidates))
  ceiling <- auxiliary_ceiling(validated$n_in_sample, config)
  if (n_possible_max > ceiling) {
    warning_list[[length(warning_list) + 1]] <- selection_issue(
      rule = "selection_ceiling_warning", severity = "warning",
      key = "Up to %d auxiliaries are available for selection, but roughly %d in-sample domain(s) support at most about %d auxiliaries (about %d in-sample domains per estimated parameter). Consider narrowing the candidate set.",
      params = list(n_possible_max, ceiling, validated$n_in_sample, config$min_obs_per_parameter)
    )
  }

  if (identical(search, "exhaustive") && length(candidates) > config$exhaustive_max_candidates) {
    return(build_selection_error(selection_issue(
      rule = "selection_exhaustive_too_large", severity = "error",
      key = "Exhaustive best-subset search considers 2^n candidate models and is only offered up to %d free auxiliaries; %d are free here (%d total, minus %d force-included/excluded). Use a stepwise strategy (forward, backward, or both) instead.",
      params = list(config$exhaustive_max_candidates, length(candidates), length(all_auxiliaries), length(union(force_include, force_exclude)))
    )))
  }

  runner <- .selection_runners[[search]]
  outcome <- runner(validated, method_key, criterion, force_include, candidates, config, progress_callback, spatial)

  snr <- if (identical(validated$aux_mode, "survey")) compute_signal_to_noise(validated) else NULL

  list(
    method = method_key, criterion = criterion, search = search,
    force_include = force_include, force_exclude = force_exclude,
    auxiliaries = outcome$auxiliaries, path = outcome$path, result = outcome$result,
    signal_to_noise = snr, warnings = warning_list, error = NULL, converged = TRUE
  )
}

#' Select auxiliaries with an explicit cross-mode contrast
#'
#' Runs selection under the mode `validated$aux_mode` actually implies
#' (`"fh_me"` for survey mode, `"fh_standard"` for census mode). When the
#' active mode is ME, it additionally runs the same search under the
#' standard model on the same candidate universe -- `fit_fh_standard()`
#' fits happily on survey-sourced auxiliaries, it simply ignores their
#' variance columns -- purely as a reference comparison, and reports which
#' auxiliaries are selected under one mode but not the other. Per CLAUDE.md
#' section A6: "Where a variable is selected under one mode and rejected
#' under the other, surface that contrast explicitly. It is one of the
#' most instructive things a trainee can see." In census mode, `contrast`
#' is always `NULL` -- there is no second mode to contrast against.
#'
#' @inheritParams select_auxiliaries
#' @return A list: `primary` (the active-mode selection result), `contrast`
#'   (the standard-mode shadow selection result, or `NULL` in census
#'   mode), `only_in_primary`/`only_in_other` (character vectors, the
#'   symmetric difference of the two auxiliary sets), `diverges` (logical).
select_auxiliaries_with_contrast <- function(validated,
                                             criterion = sae_selection_config$default_criterion,
                                             search = sae_selection_config$default_search,
                                             force_include = character(0), force_exclude = character(0),
                                             progress_callback = NULL, config = sae_selection_config) {
  primary_method <- if (identical(validated$aux_mode, "survey")) "fh_me" else "fh_standard"
  primary <- select_auxiliaries(
    validated, primary_method, criterion, search, force_include, force_exclude, progress_callback, config
  )

  contrast <- NULL
  only_in_primary <- character(0)
  only_in_other <- character(0)

  if (identical(validated$aux_mode, "survey") && isTRUE(primary$converged)) {
    contrast <- select_auxiliaries(
      validated, "fh_standard", criterion, search, force_include, force_exclude, progress_callback, config
    )
    if (isTRUE(contrast$converged)) {
      only_in_primary <- setdiff(primary$auxiliaries, contrast$auxiliaries)
      only_in_other <- setdiff(contrast$auxiliaries, primary$auxiliaries)
    }
  }

  list(
    primary = primary, contrast = contrast,
    only_in_primary = only_in_primary, only_in_other = only_in_other,
    diverges = length(only_in_primary) > 0 || length(only_in_other) > 0
  )
}
