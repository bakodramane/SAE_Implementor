# Phase 8 -- Gate 1: full offline acceptance test

**The release gate for the whole project.** Run against the actual exported bundle (`deploy/_site/`, produced by `deploy/export_shinylive.R`), served exactly as a trainee would receive it (a local static server on loopback -- the mechanism `deploy/offline_launcher/` wraps), with the complete workflow exercised for both the standard-FH case and the FH-ME-with-out-of-sample case (CLAUDE.md A11's primary use case), and with the server genuinely killed partway through to prove no live network dependency, not merely "all observed requests happened to be loopback."

## A blocking defect found and fixed before this gate could pass

The first full run-through (standard-FH dataset) surfaced a genuine, serious bug: **report generation crashed** under the real WASM build with `Error in loadNamespace: there is no package called 'textshaping'`, inside `svglite::svglite()`'s text-rendering path (`R/fct_report.R#render_plot_svg`, called from every diagnostic plot in the report). `textshaping` is a hard runtime dependency of `systemfonts` (which `svglite` uses for glyph rendering) for the code path svglite exercises, but it is only a `Suggests` of `systemfonts`, not a hard `Imports`/`Depends` -- so `shinylive::export()`'s automatic dependency scan never bundled it, even though `textshaping` **is** available as a WASM binary in the r-wasm package repository (confirmed directly against `https://repo.r-wasm.org/bin/emscripten/contrib/4.5/PACKAGES`).

This was invisible to every prior native-R test (including the full `testthat` suite, which passes) because `textshaping` happened to already be installed natively -- the same failure shape as the Phase 3 `emdi` incident documented in `docs/DEVELOPMENT.md`: a genuine runtime dependency that only surfaces when tested against the actual shipped build, not the development environment. This is exactly why Gate 1 exists.

**Fix applied** (both changes needed -- one alone is insufficient):
1. `tools/ci_dependencies.R` -- added `"textshaping"` to `ci_declared_packages`, with a comment explaining why.
2. `R/fct_report.R` -- added an inert `requireNamespace("textshaping", quietly = TRUE)` call inside `render_plot_svg()`, so that `shinylive::export()`'s static code-scanning dependency detector (which finds packages via `pkg::fn()`/`library()`/`require()`/`requireNamespace()` calls in `app.R`/`R/*.R`, not via a package's own transitive `Suggests`) actually notices the dependency and bundles it. Declaring it in `ci_declared_packages` alone was not sufficient to change what `shinylive::export()` bundles, since that list only drives `install.packages()` for CI/native use.

Re-exporting after this fix confirmed `textshaping` is now present in `deploy/_site/shinylive/webr/packages/`, and report generation succeeds in both modes (below). The full native `testthat` suite was re-run after the change and still passes (all green, no new failures).

## Method

1. Served `deploy/_site/` via `httpuv::runStaticServer(port = 7654)`, loaded `http://127.0.0.1:7654/` in a real browser (the Browser tool's Chromium pane).
2. Drove the complete workflow for each dataset via the app's own `Shiny.setInputValue` API and native DOM events dispatched on the real, rendered elements inside the app's iframe (this sandboxed browser pane cannot drive an OS file-picker dialog or literal mouse clicks on un-composited frames, so file selection used a synthetic `File`/`DataTransfer` assigned to the real `<input type=file>` and a real `change` event -- indistinguishable, from the app's perspective, from a genuine file selection).
3. Captured the full network request log across each run and confirmed every request targeted `http://127.0.0.1:7654` -- zero requests to any other host.
4. **Stronger test**: after the app had loaded once (warming the shinylive service-worker cache), killed the `httpuv` server process, confirmed the port was refused (`curl` → connection refused), and reloaded the application -- with the server dead -- to confirm it boots and remains interactive entirely from the service-worker cache, mirroring `docs/phase-0/OFFLINE-TEST.md` Layer 3 exactly.

## Result: standard-FH dataset (`inst/extdata/example_census_cereal_yield.csv`, 45 domains, 0 out-of-sample)

| Step | Result |
|---|---|
| Upload + parse | OK (45 rows, 5 columns) |
| Column mapping | Auto-guessed correctly (`domain_id`, `direct_est`, `direct_var`, `n_domain`) |
| Method | Census/standard mode (default) |
| Auxiliary selection | Selected `cultivated_area_1000ha`; selection path recorded |
| Estimation | Standard Fay-Herriot fitted; 45 in-sample, 0 out-of-sample |
| **Report generation** | **Passes** (post-fix). HTML report: 58,596 bytes, 5 embedded `<svg>` plots, `@media print` stylesheet present, no `textshaping` error |
| Dashboard | Renders; estimates table populated |
| Network | 100% loopback |

## Result: FH-ME + out-of-sample dataset (`inst/extdata/example_survey_livestock_me.csv`, 50 domains, 12 out-of-sample) -- the project's primary use case

| Step | Result |
|---|---|
| Upload + parse | OK (50 rows, 6 columns) |
| Column mapping | Auto-guessed correctly |
| Method | Survey/ME mode selected; `fodder_area_ha` → `fodder_area_ha_var` pairing auto-guessed correctly |
| Auxiliary selection | Selected `fodder_area_ha` (ME-mode search, run within the ME model per CLAUDE.md A6) |
| Estimation | FH-ME fitted; 38 in-sample, 12 out-of-sample; random-effect variance 1.923 |
| **Report generation** | **Passes** (post-fix). HTML report: 56,906 bytes, 5 embedded `<svg>` plots, explicitly mentions out-of-sample status, no `textshaping` error |
| Dashboard | Renders; 16 domains flagged (high-influence and out-of-sample flags both present, as expected for this fixture) |
| Map sub-view (no boundary file supplied) | Graceful fallback -- upload prompt shown, no error, no attempted network fetch (confirms the A8 "optional, degrades gracefully" requirement holds under WASM and offline) |
| Network | 100% loopback |

## Result: server-killed offline test (strongest layer)

1. Loaded the app once (service-worker cache warmed).
2. Confirmed the service worker registration: `scope: http://127.0.0.1:7654/, active: true, state: activated`.
3. Killed the `httpuv` process. Confirmed down: request to `http://127.0.0.1:7654/` refused.
4. Reloaded the application's iframe (the actual rendered application, not the outer static-file wrapper) with the server dead.
5. **Result: the application rebooted and became fully interactive -- Shiny loaded, the file-upload input present and functional -- in ~30 s, served entirely from the service-worker cache, with the server confirmed dead throughout.**

This reproduces Phase 0's Layer 3 result (`docs/phase-0/OFFLINE-TEST.md`) against the real application rather than the spike app, closing the "deferred to Phase 8" item that document explicitly left open. As in Phase 0, this is stronger than the deployment model requires (the deployment model only guarantees the loopback launcher is present and running; the service-worker cache is a bonus for subsequent loads).

## Caveats / residual scope

- The choropleth map's rendering **with an actual boundary file supplied** was not separately re-exercised offline in this session (time-boxed); only the no-file graceful-degradation path was confirmed under the server-killed condition. The map remains optional per A8 and Phase 0's recommendation; this is a residual verification gap, not a known defect, and should be closed before the map feature is presented as fully offline-verified to trainees.
- PDF export via the browser's native print-to-PDF was verified structurally (the report HTML embeds a `@media print` stylesheet, per CLAUDE.md A7) but the literal browser print dialog was not invoked in this sandboxed environment (no OS-level print dialog automation available here). The HTML→PDF mechanism itself is standard browser functionality outside the application's control; the load-bearing, application-specific claim -- that the report is self-contained, offline, and print-styled -- is verified.

## Conclusion

**Gate 1 is cleared for both required scenarios**, after fixing the `textshaping` defect this gate itself surfaced. The application -- standard-FH and FH-ME-with-out-of-sample alike -- runs end to end (upload → mapping → method → selection → estimation → report → dashboard) with zero external network dependency, and survives the server being killed entirely once its assets are cached. This is the strongest evidence available that the offline training deployment model (CLAUDE.md A3, Phase 8's USB-first distribution) will work in a genuinely disconnected training room.
