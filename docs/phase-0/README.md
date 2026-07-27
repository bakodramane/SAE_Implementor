# Phase 0 — WebAssembly feasibility spike

**Status: complete. Recommendation: Track A. Awaiting maintainer sign-off.**

This folder is the Phase 0 feasibility spike defined in
[`CLAUDE.md`](../../CLAUDE.md) Part B. Its single purpose was to decide whether
the SAE estimation dependency chain can run under Shinylive (WebAssembly) and to
recommend Track A, B, or C. **No application code was written** — the spike app
here exists only to force the dependency chain across to Wasm.

## Answer, in one line

`emdi` and its full spatial chain (`spdep` → `sf` → GDAL/GEOS/PROJ) compile to
WebAssembly, bundle via `shinylive::export()`, and fit both a standard
Fay–Herriot and an FH-ME model **in the browser, offline, with coefficients
bit-identical to native R**. → **Adopt Track A.**

## Contents

| File | What it is |
|---|---|
| [RECOMMENDATION.md](RECOMMENDATION.md) | The Track A recommendation, evidence, trade-offs, Track B costing, CLAUDE.md changes, and the choropleth-map verdict. **Start here.** |
| [DEPENDENCIES.md](DEPENDENCIES.md) | Package-by-package Wasm availability table, incl. the spatial chain and the `S7` export fix. |
| [PERFORMANCE.md](PERFORMANCE.md) | Measured bundle size (153 MB) and cold-load times (~30 s cold, ~15 s warm). |
| [OFFLINE-TEST.md](OFFLINE-TEST.md) | The three-layer offline test, including the server-killed run. |
| [app/app.R](app/app.R) | The minimal spike Shiny app (fits FH + FH-ME on `emdi`'s built-in `eusilcA_smpAgg`). |

## How to reproduce

Windows PowerShell. Adjust the Rscript path to your R install. R 4.5.x with
`shiny`, `shinylive`, and `emdi` installed; internet needed for the export
only.

```powershell
$RSCRIPT = "C:\Program Files\R\R-4.5.0\bin\Rscript.exe"

# 1. Sanity-check the estimators natively (optional).
& $RSCRIPT -e "shiny::runApp('docs/phase-0/app', launch.browser=TRUE)"

# 2. Export to a static Shinylive site (downloads Wasm binaries first run).
#    If this errors with '$ operator is invalid for atomic vectors', run
#    install.packages('S7') first (see DEPENDENCIES.md) and re-export.
& $RSCRIPT -e "shinylive::export('docs/phase-0/app', 'docs/phase-0/_site')"

# 3. Serve it locally and open http://127.0.0.1:7654 in a browser.
& $RSCRIPT -e "httpuv::runStaticServer('docs/phase-0/_site', port=7654)"
```

The exported `_site` (≈153 MB) is intentionally **not committed** — it is
large, reproducible from the two commands above, and would bloat the repo.

## Note for the reviewer

Everything here is evidence for the Phase 0 gate; none of it is application
code and none of it belongs in the eventual `R/` tree. Per the phase protocol,
Phase 1 does not begin until you review this and give an explicit sign-off
decision (PROCEED / PROCEED WITH CONDITIONS / DO NOT PROCEED).
