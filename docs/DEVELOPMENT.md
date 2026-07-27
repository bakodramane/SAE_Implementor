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
