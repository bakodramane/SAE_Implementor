# Development notes

Operational gotchas discovered during development that aren't worth a place in
`CLAUDE.md` but would otherwise be rediscovered by a future contributor.

## Dependency version skew before `shinylive::export()`

Before running `shinylive::export()`, ensure locally installed package
versions match those available in the r-wasm binary repository for the target
R version. A version mismatch between a locally installed package and its Wasm
counterpart can surface as an opaque resolver error (e.g. `$ operator is
invalid for atomic vectors`) rather than a clear "version mismatch" message. If
export fails with an unclear error, check package versions before assuming a
package is Wasm-unavailable.

This was hit in Phase 0: the Wasm `ggplot2` (4.0.3) depends on `S7`, but the
locally installed `ggplot2` (3.5.2) did not, so `S7` was absent from the local
library. shinylive's resolver reads each Wasm-closure package's metadata from
the local library and dereferenced the missing `S7` record, producing the
atomic-vector error above. Fixed with `install.packages("S7")`. See
[phase-0/DEPENDENCIES.md](phase-0/DEPENDENCIES.md) for the full account.

## `shiny.i18n` translation keys must not contain `&`, `<`, or `>`

`shiny.i18n::usei18n()` embeds the whole translation table into a `<script>`
tag by interpolating `jsonlite::toJSON(...)` output into a plain (non-`HTML()`
-marked) string passed to `tags$script()`. htmltools escapes `&`, `<`, `>` in
that string as if it were ordinary displayed text, producing e.g. `&amp;` in
the `<script>` element's source. Browsers do not HTML-entity-decode `<script>`
content, so the JS-side translation table ends up with the literal 5-character
sequence `&amp;` where the key should just contain `&`. Meanwhile the
`data-key` *attribute* on the corresponding DOM element (produced by
`i18n$t()`'s own wrapping) is entity-decoded normally by the browser, so it
still reads the plain `&`. The two no longer match, and the translation
silently fails to apply for that string only — everything else on the page
keeps working, which makes this easy to miss.

Found in Phase 1: a nav label "Diagnostics & report" translated to English
correctly on load but silently stayed in English after switching to French,
while every other label switched normally. Fixed by rewording to "Diagnostics
and report" rather than fighting the escaping. Avoid `&`/`<`/`>` in any
`shiny.i18n` translation key; `tests/testthat/test-translations.R` asserts
none are present in `inst/i18n/translations.json` so this cannot silently
regress.

## `usei18n(i18n)` must run before any `i18n$t()` call is evaluated

`i18n$t()`'s client-side-swappable behaviour (wrapping the translation in a
`<span class="i18n" data-key="...">`) is gated on a private `js` flag that
`usei18n(i18n)` sets via `translator$use_js()`. If any `i18n$t()` call is
evaluated before that flag is set, it silently returns a **plain,
non-retranslatable string** instead — no error, no warning.

R does not guarantee the evaluation order of a function call's named
arguments (they are lazily evaluated promises, forced in whatever order the
callee's implementation happens to touch them). Placing `usei18n(i18n)`
inside one argument (e.g. `header = tagList(usei18n(i18n), ...)`) of a call
that also has other arguments built from `i18n$t()` (e.g. `title =
i18n$t(...)`, or `nav_panel(title = i18n$t(...), ...)` passed via `...`) does
not reliably run `usei18n()` first. Force it eagerly instead, as the first
statement in the function building the UI, e.g.:

```r
ui <- function(request) {
  i18n_head <- usei18n(i18n)  # must run before any i18n$t() call below
  page_navbar(
    title = i18n$t("..."),
    header = tagList(i18n_head, ...),
    ...
  )
}
```

Found in Phase 1: on a freshly started process, every `i18n$t()` call except
one (the one textually following `usei18n(i18n)` within the same `tagList()`
argument) silently lost the ability to retranslate. This was **not visible**
when testing manually against a long-lived `shiny::runApp()` dev server,
because `i18n` is a module-level R6 object shared by reference across every
session that process serves; once *any* session's `ui()` evaluation happened
to set the `js` flag, it stayed set for the process's lifetime, masking the
bug for all later sessions on that same server. It was only exposed by a
`shinytest2` test launching a genuinely fresh process — see the new testing
rule this added to `CLAUDE.md` section A11.

## `object_usage_linter` is disabled in `.lintr`

`.lintr` sets `object_usage_linter = NULL`. This project is deliberately a
plain multi-file Shiny app, not an R package (no `DESCRIPTION`/`NAMESPACE`,
per `CLAUDE.md` section A10); `app.R` loads `R/*.R` at runtime via `source()`
in a loop. `lintr` checks each file in isolation via static analysis and has
no visibility into that dynamic, cross-file load — so with this linter
enabled, *every* call from one file into a function defined in another (e.g.
`app.R` calling `mod_upload_server()`, defined in `R/mod_upload.R`) is
reported as a call to an undefined global function. This is a structural
false positive inherent to the chosen architecture, not a real defect, and it
would recur for every new cross-file call added in later phases.

**Coverage lost as a result:** `object_usage_linter` also catches genuinely
unused local variables within a single function body (it flagged an unused
`ns <- NS(id)` during Phase 1, which was fixed by actually using `ns` rather
than suppressing the warning). With the linter off, an unused local variable
anywhere in `R/*.R` or `app.R` will no longer be caught by CI. `.lintr` itself
cannot carry an explanatory comment for this: its format is DCF (Debian
Control File), and standalone `#`-prefixed comment lines there caused a parse
error (`Invalid DCF format`) rather than being ignored, so the reasoning has
to live here instead of alongside the setting.

## `emdi::fh()`'s progress/informational messages are on stderr, not stdout

`emdi::fh(method = "me", mse_type = "jackknife")` prints one `message()` call
per domain during the jackknife MSE loop (e.g. `"domain =1"`), and both
standard and ME fits print informational notes the same way (e.g. *"Please
note that the model selection criteria are only computed based on the
in-sample domains."*). All of this is emitted via `message()` (stderr), not
`cat()`/`print()` (stdout).

`utils::capture.output()` defaults to `type = "output"` and only captures
stdout, so wrapping an `emdi::fh()` call in `capture.output()` alone does
**not** suppress any of this -- confirmed by direct testing in Phase 3, after
carrying forward an unverified assumption from the Phase 0 spike that it did.
Use `withCallingHandlers(..., message = function(m) invokeRestart(
"muffleMessage"))` (or `suppressMessages()` for a simpler blanket version) to
actually silence it. `R/fct_fh.R` and `R/fct_fh_me.R` go one step further:
their `message` handler parses each `"domain =N"` string via regex and feeds
it to an optional `progress_callback(current, total)` before muffling, which
is how they drive real, granular UI progress from the same messages that
would otherwise spam the console -- see their roxygen documentation.

## AST-walking scripts must not touch a "missing argument" placeholder

`tools/check_hardcoded_strings.R` and `tools/check_translation_coverage.R`
both walk parsed R code as call objects (`is.call()`, `as.list(e)[-1]`, and
so on) rather than using text/regex. R represents a few genuinely different
things internally as the same special "argument is missing" placeholder --
a blank argument slot in a call (e.g. the omitted row index in
`combined_data[, aux_variance_cols, drop = FALSE]`) is one; a function
formal with no default (e.g. `function(w) invokeRestart(...)`) may be
another. Touching this placeholder with an ordinary predicate like
`is.character(a)` or `is.call(a)` -- not just printing or deparsing it --
throws `argument "a" is missing, with no default` from deep inside R's own
promise handling, not from anything wrong with the calling script's logic.

Found in Phase 3: both scripts, unchanged since Phase 1/2, started crashing
outright (not silently misbehaving -- a hard R error, `Execution halted`)
the moment `R/fct_fh_me.R` introduced `combined_data[, aux_variance_cols,
drop = FALSE]`. Phase 1/2's code never happened to contain this shape, so
the crash was latent rather than absent. Fixed by wrapping each argument's
inspection in its own `tryCatch()`, treating any error as "skip this
argument, it isn't a string or a call I can safely recurse into" rather than
trying to special-case every syntactic form that can produce the
placeholder. If either script starts crashing again on a `"argument ... is
missing"` error, this is almost certainly the same class of cause.

## `library(pkg)` in a test file can mask a missing `pkg::` prefix in the app

**This is the most important gotcha in this file so far: a bug that passed
every unit test, every `shiny::testServer()` test, and every static check,
and would still have made estimation completely non-functional for every
user in the real app.**

`R/fct_estimate.R`'s `build_estimation_result()` called bare `estimators(...)`
instead of `emdi::estimators(...)`. `app.R` never runs `library(emdi)` --
only `emdi::fh()`, fully qualified -- because attaching heavy dependencies
that are only ever called through `::` buys nothing and is exactly the kind
of implicit global state this project avoids elsewhere. But every Phase 3
test file (`test-estimate-fh-standard.R`, `test-estimate-fh-me.R`,
`test-estimate-module.R`) opened with `library(emdi)`, purely to get
`data("eusilcA_smpAgg")` working conveniently. That attached the whole
package to the search path, so the bare `estimators(...)` call resolved
fine in every single test -- while silently depending on test-only setup
that production never has.

The failure mode in the real app was not a clean error, either: an
unresolved bare name inside a `shiny::observeEvent()` (not a `render*()`)
fails the observer without putting anything in the page -- no red Shiny
error banner, no changed output. The only visible symptom was the
`withProgress()` "Fitting the model..." notification staying open forever,
because the error unwound out of that block before it could close. From the
browser this looked exactly like a hang, not an error. Found only by
driving the full upload-to-estimate flow in a real (headless) Chrome via
`shinytest2::AppDriver` and clicking "Run estimation" for real -- every
`shiny::testServer()` test called `fit_fh_standard()`/`fit_fh_me()` directly
in a process that had, by then, already loaded `library(emdi)` from an
earlier test file in the same run, so even they did not catch it.

Fixed by qualifying the call (`emdi::estimators(...)`) and, just as
importantly, removing `library(emdi)` from all three test files (replaced
with `data("eusilcA_smpAgg", package = "emdi", envir = environment())`,
which loads the built-in dataset without attaching the package) so the test
suite can no longer mask this class of bug. **Any test file for code that
calls another package only via `::` must not attach that package itself** --
doing so for convenience quietly defeats the one thing namespacing is
supposed to guarantee.

## A newly-added runtime dependency must be added to CI's install list in the same change

Fixing the bug above exposed a second, distinct gap: CI's "Install R package
dependencies" step never included `emdi` at all, even though Phase 3 made it
a genuine runtime dependency of `R/fct_fh.R` and `R/fct_fh_me.R`. Every local
test run passed, because `emdi` had already been installed locally back in
Phase 0's feasibility spike and simply never needed reinstalling -- so there
was no moment where its absence from CI's declared list was ever exercised,
until a genuinely fresh CI runner (which starts with nothing beyond base R)
hit it and failed at test *collection*, before a single assertion ran.

This is the environment-provisioning version of the same shape of bug as the
`library(emdi)`-in-tests issue above, and the Phase 1/2 fresh-process and
idle-state rules in `CLAUDE.md` section A11: a state that is always already
satisfied in the environment you happen to be working in is a state that
isn't actually being tested.

Fixed two ways, deliberately not just the minimal patch:

1. `emdi` added to `tools/ci_dependencies.R`, plus an explicit
   `apt-get install` step in `.github/workflows/ci.yml` for the system
   libraries (`libgdal-dev`, `libgeos-dev`, `libproj-dev`,
   `libudunits2-dev`) its spatial dependency chain (`sf`, `spdep`, ...)
   needs to build, even from an RSPM binary.
2. `tools/ci_dependencies.R` is now the **single declared list** the CI
   workflow installs from, and `tools/check_declared_dependencies.R` (also
   wired into CI) walks `app.R`/`R/*.R` for every `pkg::fn()` call and
   every `library()`/`require()`/`requireNamespace()`, and fails the build
   if anything used is missing from that list. A future phase that starts
   calling a new package (`DT`, `plotly`, `quarto`, ... per the later-phase
   plan in `CLAUDE.md` Part B) will get a clear, immediate, named failure
   here instead of a repeat of this incident.
