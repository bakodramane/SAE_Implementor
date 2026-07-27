# Phase 0 — Dependency table (WebAssembly availability)

**Question this table answers:** can every R package in the SAE estimation
dependency chain be resolved to a WebAssembly binary and loaded under
Shinylive? In particular, does `emdi` and its transitive spatial chain
(`spdep` → `sf` → GDAL / GEOS / PROJ) survive the crossing to Wasm?

**Method.** Two independent sources of evidence:

1. **The r-wasm binary repository index.** Queried
   `https://repo.r-wasm.org/bin/emscripten/contrib/4.5/PACKAGES` (5.3 MB, the
   package index for the webR/Shinylive binary distribution) and read off the
   `Version:` field for every package of interest.
2. **The actual export.** Ran `shinylive::export()` on the Phase 0 spike app
   ([app/app.R](app/app.R)), which resolves `emdi`'s full dependency closure,
   downloads the Wasm binary for each, and bundles them. **88 packages** were
   downloaded and bundled successfully. The app then fitted both a standard
   Fay–Herriot and an FH–ME model **in the browser**, producing coefficients
   bit-identical to native R (see [RECOMMENDATION.md](RECOMMENDATION.md)).

**Headline result: the entire chain is available as Wasm and runs.** There is
no missing binary anywhere in `emdi`'s closure. The spatial dependencies that
CLAUDE.md flagged as the hardest class — `sf`, `spdep`, and the C/C++
geometry libraries beneath them — are all precompiled and present.

The Wasm runtime is **webR running R 4.6.0** (the `emscripten/contrib/4.5`
repository path is a webR build-tree convention; the running interpreter
reports `R version 4.6.0 (2026-04-24)`).

## Critical chain

| Package | Role | Wasm binary? | Source | Fallback if unavailable |
|---|---|---|---|---|
| `emdi` | FH + FH-ME estimators (`fh`, `method="me"`) | **Yes** — 2.2.3 | repo.r-wasm.org | Track B: reimplement FH/FH-ME on `stats`+`nlme`+`MASS` |
| `spdep` | spatial weights (transitive via emdi) | **Yes** — 1.4-2 | repo.r-wasm.org | Not needed for v1 estimation; only spatial FH (out of scope A5.4) |
| `sf` | simple features; pulls GDAL/GEOS/PROJ | **Yes** — 1.1-0 | repo.r-wasm.org | Drop; only needed for the optional choropleth map (A8) |
| `sp` | legacy spatial classes | **Yes** — 2.2-1 | repo.r-wasm.org | as `sf` |
| `spData` | spatial example data | **Yes** — 2.3.4 | repo.r-wasm.org | as `sf` |
| `s2` | S2 spherical geometry (C++) | **Yes** — 1.1.7 | repo.r-wasm.org | as `sf` |
| `units` | units of measurement (needs udunits2) | **Yes** — 1.0-1 | repo.r-wasm.org | as `sf` |
| `wk` | well-known geometry (C++) | **Yes** — 0.9.5 | repo.r-wasm.org | as `sf` |
| `classInt` | class intervals (choropleth breaks) | **Yes** — 0.4-11 | repo.r-wasm.org | as `sf` |
| `e1071` / `proxy` | `sf` helpers | **Yes** — 1.7-17 / 0.4-29 | repo.r-wasm.org | as `sf` |
| `deldir` / `KernSmooth` | `spdep` helpers | **Yes** — 2.0-4 / 2.23-26 | repo.r-wasm.org | as `sf` |

**On GDAL / GEOS / PROJ.** These are C/C++ system libraries, not R packages,
so they do not appear as rows in an R package index. They are compiled to
WebAssembly by the r-wasm project and **statically linked into the `sf` (and
`s2`, `units`) Wasm binaries**. Their availability is proven transitively:
`sf` downloaded, bundled, and — critically — a fresh `library(sf)`-capable
runtime loaded in the browser without error. We did not need to compile them
ourselves; the r-wasm project already has.

## Core estimation and app packages

| Package | Wasm version | Needed for |
|---|---|---|
| `shiny` | 1.11.1.8000 | app framework |
| `bslib` | 0.10.0 | UI shell (Phase 1, A8 dashboard) |
| `nlme` | 3.1-169 | mixed-model machinery (Track B core) |
| `MASS` | 7.3-65 | GLS / robust helpers (Track B core) |
| `Matrix` | 1.7-5 | linear algebra |
| `ggplot2` | 4.0.3 | report/dashboard plots (pulls `S7` 0.2.2) |
| `saeRobust` | (bundled) | robust FH (out of scope v1, pulled by emdi) |

## Downstream packages the later phases will need (all confirmed present)

| Package | Wasm version | Phase |
|---|---|---|
| `shiny.i18n` | 0.3.0 | Phase 1 localisation (A9) |
| `DT` | 0.34.0 | Phase 6 estimates table (A8) |
| `plotly` | 4.12.0 | Phase 6 interactive charts (A8) |
| `leaflet` | 2.2.3 | Phase 6 **optional choropleth map** (A8) |
| `quarto` | 1.5.1 | Phase 5 report (A7) |
| `rmarkdown` | 2.31 | Phase 5 report fallback |
| `knitr` | 1.51 | Phase 5 report |

`shiny.i18n`, `DT`, `plotly`, `leaflet`, `quarto`, `rmarkdown` were **not**
part of this spike's export — their availability was confirmed directly against
the r-wasm index, not by loading them in-browser. They are listed here so the
Phase 1–6 planning rests on checked facts, but each should be re-verified by
actual in-browser load when its phase arrives. In particular Quarto rendering
under webR (A7) is a known unknown and must be proven in Phase 5.

## Complete list of packages bundled by the spike export (88)

`aoos, assertthat, backports, BBmisc, boot, brew, callr, cellranger,
checkmate, class, classInt, data.table, DBI, deldir, desc, diagonals, dplyr,
e1071, emdi, evaluate, farver, formula.tools, generics, ggplot2, ggrepel,
gridExtra, gtable, highr, HLMdiag, hms, isoband, janitor, KernSmooth, knitr,
labeling, lattice, lubridate, MASS, Matrix, mgcv, minty, modules, moments,
nlme, openxlsx, operator.tools, parallelMap, pbapply, pillar, pkgbuild,
pkgconfig, pkgload, plyr, processx, proxy, ps, purrr, RColorBrewer, readODS,
rematch, reshape2, roxygen2, rprojroot, s2, S7, saeRobust, scales, sf,
snakecase, sp, spData, spdep, stringi, stringr, tibble, tidyr, tidyselect,
timechange, tzdb, units, utf8, vctrs, viridisLite, wk, xfun, xml2, yaml, zip`

Several of these are build/dev-time dependencies that `emdi` declares but that
are not needed at runtime to fit a model (`roxygen2`, `pkgbuild`, `pkgload`,
`callr`, `processx`, `ps`, `desc`, `brew`, `rprojroot`). They inflate the
bundle and are a candidate for trimming in Phase 8 — see
[PERFORMANCE.md](PERFORMANCE.md) and [RECOMMENDATION.md](RECOMMENDATION.md).

## One environment issue found (and fixed)

`shinylive::export()` **0.5.0** aborted the first run with
`$ operator is invalid for atomic vectors`, immediately after the warning
`no package 'S7' was found`. Root cause: version skew between the local R
library and the r-wasm repo. The Wasm `ggplot2` is 4.0.3, which depends on the
newer `S7` package; the locally installed `ggplot2` was 3.5.2, which does not,
so `S7` was absent from the local library. shinylive's resolver reads each
Wasm-closure package's metadata from the *local* library and dereferenced the
missing `S7` record with `$`. **Fix:** `install.packages("S7")` locally, after
which the export completed cleanly. This is a local-toolchain quirk, not a Wasm
availability problem, but it must be recorded in the Phase 8 build
instructions: the build machine's package versions must be reconcilable with
the r-wasm repo, or the resolver trips over closure-only packages.
