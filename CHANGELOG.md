# Changelog

## v1.0.0 -- 2026-07-30

First tagged release. Phases 0 through 8 of the CLAUDE.md build plan are complete: WebAssembly feasibility (Track A, `emdi`), application scaffolding and bilingual (EN/FR) localisation, data intake and validation, the standard and measurement-error Fay-Herriot estimation core, automatic auxiliary selection, the diagnostic report and quality-check dashboard, bundled training datasets and user guides, and this phase's packaging and deployment work.

### Packaging and deployment (Phase 8)

- `deploy/export_shinylive.R`: reproducible static Shinylive/WebAssembly export.
- `deploy/build_offline_zip.R` + `deploy/offline_launcher/`: the offline training bundle -- a local static-server launcher (R/httpuv, with a Python fallback) plus bilingual (EN/FR) trainee instructions. WASM assets require this launcher; they will not load over a plain `file://` path.
- `docs/phase-8/USB-DISTRIBUTION.md`: the default distribution channel for training deployments -- build once, duplicate to any number of USB drives with a plain file copy, no per-drive rebuild.
- `.github/workflows/publish-shinylive.yml`: builds and publishes the static site to GitHub Pages on each version tag, as the connectivity-permitting alternative to the USB channel.
- `docs/phase-8/HANDOVER-FAO-WEB.md`: hosting requirements for the FAO web team (HTTPS required for the service-worker-based cross-origin isolation; no other special server configuration needed).

### Fixed

- **Report generation crashed under the real WASM build** with `there is no package called 'textshaping'`, inside `svglite`'s SVG text rendering (`R/fct_report.R`). `textshaping` is a hard runtime dependency of `systemfonts`/`svglite` for this code path but was never bundled into the WASM export, because it is only a `Suggests` of `systemfonts` and nothing in the codebase referenced it directly for `shinylive::export()`'s dependency scanner to notice. Invisible to every native-R test, including the full `testthat` suite, because `textshaping` happened to already be installed natively. Found and fixed during this phase's Gate 1 offline acceptance test, which runs specifically against the exported WASM build rather than native R -- see `docs/phase-8/OFFLINE-ACCEPTANCE.md`. Fixed by declaring the dependency in `tools/ci_dependencies.R` and adding a real (if inert) reference in `R/fct_report.R` so the export's dependency scan bundles it.

### Verified

- **Gate 0** (`docs/phase-8/PERFORMANCE.md`): dashboard rendering responsiveness measured against the real exported WASM build at 250 domains (above the 200-domain bar in CLAUDE.md section A8) -- table sort/filter is effectively instantaneous; each dashboard plot view renders in ~10-13 s on first visit. Selection and estimation compute time in ME mode at this scale (~3-4 minutes combined) is documented as a training-delivery planning consideration, not a packaging defect -- it is inherent to WASM's single-threaded execution of the ME jackknife MSE, already mitigated by the Phase 3 progress-indicator requirement.
- **Gate 1** (`docs/phase-8/OFFLINE-ACCEPTANCE.md`, the release gate for the whole project): the complete workflow -- upload, column mapping, method selection, auxiliary selection, estimation, report generation and download, and the interactive dashboard -- verified end to end with zero external network requests, for both a standard-FH dataset and an FH-ME-with-out-of-sample dataset (the project's primary use case, CLAUDE.md section A11). Verified again with the local server killed entirely after the service-worker cache was warmed: the application reboots and remains fully interactive with no server and no network in the path.

### Known limitations carried forward

- The choropleth map's rendering with an actual boundary file supplied was not separately re-verified offline in this release cycle; only the no-file graceful-degradation path was confirmed under the server-killed condition.
- The French-language review of the user guide, training materials, and interface by a French-speaking statistician (CLAUDE.md section A9) remains outstanding and should be completed before external training use.
