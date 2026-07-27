#!/usr/bin/env Rscript
# Fails (exit 1) if any i18n$t()/i18n$translate() call, or any validation/
# parse "key" template (list(..., key = "...", ...), the pattern used by
# R/utils_validate.R and R/utils_parse.R for messages rendered later via
# i18n$t(issue$key)), references a string not present in
# inst/i18n/translations.json's "en" column. Complements
# tools/check_hardcoded_strings.R, which catches bare UI strings; this
# catches the opposite mistake -- a real i18n$t() call whose key was never
# added to the translation file, or a typo between the two.

is_i18n_call <- function(fn) {
  is.call(fn) && identical(fn[[1]], as.name("$")) &&
    as.character(fn[[3]]) %in% c("t", "translate")
}

found_keys <- new.env()
found_keys$items <- character(0)

collect <- function(e) {
  if (!is.call(e)) return(invisible())

  fn <- e[[1]]
  args <- as.list(e)[-1]
  arg_names <- names(args)
  if (is.null(arg_names)) arg_names <- rep("", length(args))

  if (is_i18n_call(fn) && length(args) >= 1 && is.character(args[[1]])) {
    found_keys$items <- c(found_keys$items, args[[1]])
  }

  for (i in seq_along(args)) {
    a <- args[[i]]
    if (identical(arg_names[i], "key") && is.character(a) && length(a) == 1) {
      found_keys$items <- c(found_keys$items, a)
    } else if (is.call(a)) {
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
