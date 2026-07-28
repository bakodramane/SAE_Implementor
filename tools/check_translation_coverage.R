#!/usr/bin/env Rscript
# Fails (exit 1) if any i18n$t()/i18n$translate() call, or any validation/
# parse "key" template (list(..., key = "...", ...), the pattern used by
# R/utils_validate.R and R/utils_parse.R for messages rendered later via
# i18n$t(issue$key)), references a string not present in
# inst/i18n/translations.json's "en" column. Complements
# tools/check_hardcoded_strings.R, which catches bare UI strings; this
# catches the opposite mistake -- a real i18n$t() call whose key was never
# added to the translation file, or a typo between the two.
#
# Known limitation: a call whose key argument is not a literal string --
# e.g. i18n$t(get_estimation_method(r$method)$label_key), used by
# R/mod_estimate.R to translate a registry entry's label -- is invisible to
# this static walk. Such keys must be added to translations.json by hand and
# will show up harmlessly in the "present but not referenced" info list
# below, never as a failure.

is_i18n_call <- function(fn) {
  is.call(fn) && identical(fn[[1]], as.name("$")) &&
    as.character(fn[[3]]) %in% c("t", "translate")
}

found_keys <- new.env()
found_keys$items <- character(0)

collect <- function(e) {
  if (!is.call(e)) return(invisible())

  fn <- e[[1]]

  # See the matching comment in tools/check_hardcoded_strings.R: a
  # function-definition's formals pairlist must never be walked as a
  # generic argument list -- a formal with no default throws "argument
  # ... is missing, with no default" the moment it is touched. Recurse
  # into the body only.
  if (is.symbol(fn) && identical(as.character(fn), "function")) {
    body <- e[[3]]
    if (is.call(body)) collect(body)
    return(invisible())
  }

  args <- as.list(e)[-1]
  arg_names <- names(args)
  if (is.null(arg_names)) arg_names <- rep("", length(args))

  first_ok <- tryCatch({
    first_is_char <- length(args) >= 1 && is.character(args[[1]])
    TRUE
  }, error = function(err) FALSE)
  if (isTRUE(first_ok) && is_i18n_call(fn) && isTRUE(first_is_char)) {
    found_keys$items <- c(found_keys$items, args[[1]])
  }

  for (i in seq_along(args)) {
    # A blank argument slot (e.g. the row position in x[, cols]) or a
    # function-definition's own formals is represented internally as R's
    # special "missing argument" value; merely testing it with
    # is.character()/is.call() throws "argument ... is missing, with no
    # default" from deep inside R's own promise handling, not from
    # anything in this script's logic. Skip anything unsafe to look at.
    ok <- tryCatch(
      {
        a <- args[[i]]
        is_key <- identical(arg_names[i], "key") && is.character(a) && length(a) == 1
        is_call_arg <- is.call(a)
        TRUE
      },
      error = function(err) FALSE
    )
    if (!ok) next

    if (is_key) {
      found_keys$items <- c(found_keys$items, a)
    } else if (is_call_arg) {
      collect(a)
    }
  }
  invisible()
}

files <- c("app.R", list.files("R", pattern = "\\.R$", full.names = TRUE))
for (f in files) {
  exprs <- parse(f, keep.source = FALSE)
  for (e in as.list(exprs)) collect(e)
}

used_keys <- sort(unique(found_keys$items))

translations <- jsonlite::fromJSON("inst/i18n/translations.json")
known_keys <- translations$translation$en

missing <- setdiff(used_keys, known_keys)
unused <- setdiff(known_keys, used_keys)

if (length(missing) > 0) {
  cat("Translation coverage check FAILED -- used in code but missing from inst/i18n/translations.json:\n\n")
  for (k in missing) cat(sprintf("  - %s\n", k))
  cat(sprintf("\n%d missing key(s).\n", length(missing)))
}

if (length(unused) > 0) {
  cat(sprintf("\nInfo: %d translation(s) present but not referenced in code (not a failure):\n", length(unused)))
  for (k in unused) cat(sprintf("  - %s\n", k))
}

if (length(missing) > 0) {
  quit(status = 1)
} else {
  cat("Translation coverage check: OK (every i18n key used in code exists in translations.json).\n")
  quit(status = 0)
}
