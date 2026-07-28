#!/usr/bin/env Rscript
# Fails (exit 1) if any UI-position function call in app.R or R/*.R passes a
# bare string literal instead of routing it through i18n$t()/i18n$translate().
# See CLAUDE.md section A9: "No hard-coded user-facing strings anywhere in
# the codebase."
#
# Method: parse each file into real R call objects (not text/regex) and walk
# the call tree. A literal is flagged when it is an unnamed argument to a
# known UI-tag function (h1, p, div, ...) or a named argument known to carry
# display text (label, title, placeholder, ...), unless the immediate call is
# i18n$t()/i18n$translate() or another exempt (non-UI) call.
#
# Known limitation: named-vector element names used as display text, e.g.
# choices = c("Yes" = "yes"), are not inspected -- only argument *values* are
# checked, not names attached to a literal inside a nested c(). The one
# occurrence in this codebase (the language picker's endonym labels) is a
# deliberate, documented exception -- see app.R.

ui_tag_functions <- c(
  "h1", "h2", "h3", "h4", "h5", "h6", "p", "div", "span", "strong", "em",
  "helpText", "markdown", "titlePanel", "code", "pre", "a",
  "card_header", "card_title"
)

ui_text_args <- c(
  "label", "title", "placeholder", "buttonLabel", "notification"
)

non_ui_args <- c(
  "inputId", "outputId", "id", "class", "style", "href", "src", "ns",
  "session", "width", "height", "icon", "value", "min", "max", "step",
  "accept", "multiple", "selected", "choicesOpt", "translation_json_path",
  "port", "host"
)

exempt_calls <- c(
  "stop", "warning", "message", "cat", "library", "require",
  "requireNamespace", "source", "system.file", "file.path", "NS",
  "moduleServer", "addResourcePath", "readLines", "writeLines",
  "structure", "setNames", "Sys.setenv", "Sys.getenv", "sprintf",
  "grepl", "grep", "gsub", "sub", "match.arg", "packageVersion", "c"
)

is_i18n_call <- function(fn) {
  is.call(fn) && identical(fn[[1]], as.name("$")) &&
    as.character(fn[[3]]) %in% c("t", "translate")
}

call_name <- function(fn) {
  if (is.symbol(fn)) return(as.character(fn))
  if (is.call(fn) && identical(fn[[1]], as.name("::"))) return(as.character(fn[[3]]))
  if (is.call(fn) && identical(fn[[1]], as.name("$"))) return(as.character(fn[[3]]))
  NA_character_
}

violations <- new.env()
violations$items <- list()

check_expr <- function(e, file, line) {
  if (!is.call(e)) return(invisible())

  fn <- e[[1]]

  # A function-DEFINITION expression (e.g. a callback passed inline to
  # withCallingHandlers()) is itself a call whose head is the symbol
  # `function`, and as.list()'s second element is the formals -- a
  # pairlist, not a plain argument list. A formal with no default (the
  # common case: function(w) ...) is internally a special "argument is
  # missing" placeholder, and merely extracting/testing it the way a
  # normal call's arguments are walked below throws "argument ... is
  # missing, with no default" from deep inside R's own promise handling,
  # not from anything in this script's logic. Recurse into the body only;
  # formal parameter names are never UI text.
  if (is.symbol(fn) && identical(as.character(fn), "function")) {
    body <- e[[3]]
    if (is.call(body)) check_expr(body, file, line)
    return(invisible())
  }

  fname <- call_name(fn)
  exempt <- is_i18n_call(fn) || (!is.na(fname) && fname %in% exempt_calls)

  args <- as.list(e)[-1]
  arg_names <- names(args)
  if (is.null(arg_names)) arg_names <- rep("", length(args))

  for (i in seq_along(args)) {
    # A blank argument slot (e.g. the row position in x[, cols]) is
    # represented internally as R's special "missing argument" value;
    # merely testing it with is.character()/is.call() throws "argument
    # ... is missing, with no default" from deep inside R's own promise
    # handling, not from anything in this script's logic. Skip any
    # argument that isn't safe to even look at, rather than crash.
    ok <- tryCatch(
      {
        a <- args[[i]]
        aname <- arg_names[i]
        is_char <- is.character(a) && length(a) == 1 && nzchar(trimws(a))
        is_call_arg <- is.call(a)
        TRUE
      },
      error = function(err) FALSE
    )
    if (!ok) next

    if (is_char) {
      if (!exempt && !(aname %in% non_ui_args)) {
        flagged <- (aname == "" && !is.na(fname) && fname %in% ui_tag_functions) ||
          (aname %in% ui_text_args)
        if (flagged) {
          violations$items[[length(violations$items) + 1]] <- list(
            file = file, line = line,
            call = if (is.na(fname)) "?" else fname, text = a
          )
        }
      }
    } else if (is_call_arg) {
      check_expr(a, file, line)
    }
  }
  invisible()
}

files <- c("app.R", list.files("R", pattern = "\\.R$", full.names = TRUE))

for (f in files) {
  exprs <- tryCatch(parse(f, keep.source = TRUE), error = function(e) {
    cat(sprintf("PARSE ERROR in %s: %s\n", f, conditionMessage(e)))
    quit(status = 1)
  })
  srefs <- attr(exprs, "srcref")
  expr_list <- as.list(exprs)
  for (i in seq_along(expr_list)) {
    ln <- if (!is.null(srefs) && !is.null(srefs[[i]])) srefs[[i]][1] else NA_integer_
    check_expr(expr_list[[i]], f, ln)
  }
}

if (length(violations$items) > 0) {
  cat("Hard-coded UI string check FAILED:\n\n")
  for (v in violations$items) {
    cat(sprintf(
      "  %s:%s: %s(...) has a bare string argument: %s\n",
      v$file, if (is.na(v$line)) "?" else v$line, v$call,
      dQuote(v$text, q = FALSE)
    ))
  }
  cat(sprintf("\n%d violation(s). Wrap user-facing text in i18n$t().\n", length(violations$items)))
  quit(status = 1)
} else {
  cat("Hard-coded UI string check: OK (no bare literals found in UI position).\n")
  quit(status = 0)
}
