#!/usr/bin/env Rscript
# Fails (exit 1) if app.R or R/*.R calls pkg::fn()/pkg:::fn(), or attaches a
# package via library()/require()/requireNamespace(), for any package not
# declared in tools/ci_dependencies.R -- the same list the CI workflow
# installs from. Existing purely to prevent a repeat of the Phase 3
# incident this project actually hit: emdi became a genuine runtime
# dependency of R/fct_fh.R and R/fct_fh_me.R without CI's install step
# being updated to match. Locally, emdi was already installed from earlier
# work, so the gap was invisible until a genuinely fresh CI runner hit it
# -- see docs/DEVELOPMENT.md. A package actually used but never declared
# is exactly the failure mode this script exists to catch, immediately and
# loudly, rather than as an obscure test-collection error later.
#
# Base/recommended packages that ship with R itself (and so are never
# installed via install.packages() in CI) are exempt.
base_packages <- c(
  "base", "stats", "utils", "methods", "grDevices", "graphics", "datasets",
  "tools", "compiler", "parallel", "splines", "stats4", "tcltk", "grid"
)

source("tools/ci_dependencies.R")

used <- new.env()
used$packages <- character(0)

record <- function(pkg) {
  if (is.character(pkg) && length(pkg) == 1 && nzchar(pkg) && !(pkg %in% base_packages)) {
    used$packages <- c(used$packages, pkg)
  }
}

walk <- function(e) {
  if (!is.call(e)) return(invisible())

  fn <- e[[1]]

  # See tools/check_hardcoded_strings.R for why function-definition bodies
  # must be recursed into directly rather than walking their formals as a
  # generic argument list.
  if (is.symbol(fn) && identical(as.character(fn), "function")) {
    body <- e[[3]]
    if (is.call(body)) walk(body)
    return(invisible())
  }

  # A call `pkg::fn(...)` has, as ITS OWN function part (e[[1]]), the call
  # `::`(pkg, fn) -- not a bare symbol. Checking whether `fn` itself is a
  # symbol named "::" (as an earlier version of this script did) never
  # matches anything real and silently detects nothing; this must instead
  # check whether `fn` is a call whose own head is `::`/`:::`.
  if (is.call(fn) && is.symbol(fn[[1]]) && as.character(fn[[1]]) %in% c("::", ":::")) {
    record(as.character(fn[[2]]))
  } else if (is.symbol(fn) && as.character(fn) %in% c("library", "require", "requireNamespace")) {
    ok <- tryCatch(
      {
        arg1 <- e[[2]]
        pkg_name <- if (is.character(arg1)) arg1 else as.character(arg1)
        TRUE
      },
      error = function(err) FALSE
    )
    if (ok) record(pkg_name)
  }

  args <- as.list(e)[-1]
  for (i in seq_along(args)) {
    ok <- tryCatch(
      {
        a <- args[[i]]
        is_call_arg <- is.call(a)
        TRUE
      },
      error = function(err) FALSE
    )
    if (ok && is_call_arg) walk(a)
  }
  invisible()
}

files <- c("app.R", list.files("R", pattern = "\\.R$", full.names = TRUE))
for (f in files) {
  exprs <- parse(f, keep.source = FALSE)
  for (e in as.list(exprs)) walk(e)
}

used_packages <- sort(unique(used$packages))
undeclared <- setdiff(used_packages, ci_declared_packages)

if (length(undeclared) > 0) {
  cat("Declared-dependency check FAILED -- used in app code but not in tools/ci_dependencies.R:\n\n")
  for (p in undeclared) cat(sprintf("  - %s\n", p))
  cat(sprintf("\n%d undeclared package(s). Add each to ci_declared_packages before merging.\n", length(undeclared)))
  quit(status = 1)
} else {
  cat("Declared-dependency check: OK (every package app.R/R/*.R uses is in tools/ci_dependencies.R).\n")
  quit(status = 0)
}
