# Phase 0 — Performance figures

All figures measured on the maintainer's Windows 11 development machine
(local R 4.5.0 for the export toolchain; webR R 4.6.0 in the browser). These
are **measured, not estimated**. Treat them as an upper bound on capable
hardware and a rough guide only — a training-room laptop in the field will be
slower, and the one-time download time depends entirely on local bandwidth,
which cannot be measured here.

## Exported bundle size on disk

Export of the spike app ([app/app.R](app/app.R)) via `shinylive::export()`:

| Component | Size |
|---|---|
| **Total exported folder** | **153.0 MB** (277 files) |
| — webR runtime + base (interpreter, base R, shinylive JS/CSS) | ~65 MB |
| — bundled Wasm R packages (`shinylive/webr/packages`, 88 pkgs) | 87.7 MB |

### Heaviest bundled packages

| Package | Size (MB) |
|---|---|
| stringi | 13.4 |
| sf | 9.8 |
| ggplot2 | 7.1 |
| spdep | 4.8 |
| sp | 4.7 |
| emdi | 4.2 |
| spData | 3.7 |
| Matrix | 2.8 |
| s2 | 2.6 |
| data.table | 2.3 |

The spatial chain (`sf` + `spdep` + `sp` + `spData` + `s2` ≈ **25.6 MB**),
`stringi` (13.4 MB), and `ggplot2` (7.1 MB) dominate the package payload.

**Trimming headroom.** ~10 of the 88 packages are build/dev-time dependencies
(`roxygen2`, `pkgbuild`, `pkgload`, `callr`, `processx`, `ps`, `desc`, `brew`,
`rprojroot`, `parallelMap`) that a running app never calls. If the optional
choropleth map (A8) is dropped, the whole spatial chain (~25.6 MB) also leaves
the bundle, since `emdi`'s *estimation* path does not require `sf`/`spdep` —
those come in transitively through `emdi`'s mapping helpers. A production build
that prunes dev deps and defers mapping could plausibly land around
**90–100 MB**. This is a Phase 8 optimisation, quantified here only to show the
ceiling is not fixed at 153 MB.

## Cold-load time (browser)

"Cold load" here means: from navigation to the point where **both** models are
fitted and their coefficients are rendered in the page — i.e. webR boots, the
Wasm package binaries are materialised into the virtual filesystem, `emdi` and
its chain are attached, and two Fay–Herriot models (including the ME jackknife
MSE over 94 domains) actually run.

Served from a **local static server** (`httpuv::runStaticServer`, loopback) —
which is exactly the offline deployment scenario, no internet in the path:

| Scenario | Time to both models rendered |
|---|---|
| **Empty cache** (service-worker cache cleared, first materialisation) | **~30 s** (bracketed: nothing rendered at ~24 s, complete by ~30–33 s) |
| **Warm reload** (assets already in service-worker cache) | **~15 s** |
| **Offline, server stopped** (served entirely from service-worker cache) | **~30 s** |

Measurement notes and honesty caveats:

- Timings were taken by polling the app iframe's DOM from the parent page and
  reading the browser's `performance` clock; roughly ±3 s, with a few seconds
  of tool-call latency in the loosest readings. They are deliberately reported
  as ranges, not false-precision single numbers.
- The two model fits are a real part of this time. The FH-ME **jackknife MSE**
  loops over all 94 domains and is the single most expensive step. A
  production app would not fit on load; it would fit on user action behind the
  progress indicator CLAUDE.md A-Phase-3 already mandates. So the *interface*
  becomes usable well before 30 s — the header UI rendered in under ~10 s in
  every run; the 30 s is time-to-computation-complete.
- **Download time is not included and was not measured.** These figures assume
  the 153 MB is already local (the offline bundle case). Over a real network
  the first-ever load also pays to download up to 153 MB; in a training room
  with poor connectivity that is the dominant cost and is exactly why the
  offline zip (CLAUDE.md A3) exists.

## Export time (build-side, informational)

`shinylive::export()` end to end: **~60 s** with the r-wasm binaries already in
the local shinylive cache; **~230 s** on the very first run, which also
downloaded the shinylive assets (v0.10.12) and all 88 Wasm binaries over the
network. This is a maintainer/CI cost, not a user-facing one.
