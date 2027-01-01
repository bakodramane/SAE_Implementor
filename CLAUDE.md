# CLAUDE.md — SAE_Implementor

**Project constitution and phased build plan. Read this file in full at the start of every session.**

> **Note on file structure.** This document has two parts. **Part A** is the constitution — always in context. **Part B** is the phase plan. If context pressure becomes a problem after Phase 3, move Part B into `docs/PHASES.md` and replace it here with a pointer, plus a one-line status marker for the current phase.

---

# PART A — CONSTITUTION

## A1. What this project is

**SAE_Implementor** is an open-source application that takes a prepared CSV of area-level direct estimates and auxiliary variables, and produces small area estimates (SAE) with automatic auxiliary variable selection, a full diagnostic report, and an interactive quality-check dashboard.

**Audience.** Statisticians in national statistical offices and ministries of agriculture in developing countries, many of whom are competent survey practitioners with limited R programming experience. The application must be usable by someone who has never written an R script.

**Distribution.** Hosted by the FAO Statistics Division and used as the practical tool in in-country SAE training courses. It must therefore work in training rooms with poor or absent internet connectivity.

**Languages.** English and French, switchable at runtime, covering the interface, all validation and error messages, the dashboard, and the exported report.

### Design principles, in priority order

1. **Never produce a silently wrong estimate.** Every failure mode gets an explicit, translated, actionable message. When the model is unreliable, say so loudly in the interface and in the report.
2. **Teach while computing.** This is a training tool. Show the selection path, the diagnostics, and the reasoning, rather than only the final numbers.
3. **Work offline.** Any feature that depends on live internet at run time is out of scope.
4. **Reproducibility.** Every run must be reproducible from the uploaded CSV plus the exported settings file.

---

## A2. Hard environment constraints

- **Local machine is Windows PowerShell.** No bash. No `gh` CLI. Chain commands with `;` or separate lines, never `&&`.
- **GitHub PR operations are performed manually by the maintainer** through the web interface. Claude Code prepares branches and commits, and states clearly what the maintainer must do.
- **Strict branch sequencing.** A branch for Phase *N* is cut from `main` only after Phase *N−1* has been merged into `main` and signed off. Out-of-sequence merges have previously broken production in a sibling project and cost a full diagnostic session. Do not begin a phase branch without confirming `main` contains the previous phase.
- **No phase begins without explicit written sign-off from the maintainer.**

---

## A3. Architecture

**Framework: R Shiny.** The required estimators exist only in R. `emdi::fh()` provides both the standard Fay–Herriot model and the measurement-error variant via `method = "me"`.

**Distribution target: Shinylive (WebAssembly).** One static build serves both delivery modes:

- **Online** — a folder of static files hosted on the FAO Statistics Division website. No Shiny Server, no Posit Connect, no server-side compute.
- **Offline** — the same folder shipped as a downloadable zip with a small local static-server launcher. WebAssembly assets will not load over `file://`, so the launcher is mandatory; after first load the application runs with networking fully disabled.

**The Phase 0 gate — resolved.** Phase 0 confirmed Track A: `emdi` 2.2.3 and its full spatial dependency chain (`spdep` 1.4-2, `sf` 1.1-0, `s2`, `units`, `wk`, `classInt`, with GDAL/GEOS/PROJ statically linked into the Wasm binaries) resolve correctly via the r-wasm repository and run under Shinylive. Both the standard FH and FH-ME estimators were verified in-browser with coefficients bit-identical to native R, and full offline operation was confirmed with the local server stopped entirely. Evidence: `docs/phase-0/`. Tracks B and C are retained below as documented fallbacks — Track B is costed at roughly 3–4 sessions — but are not the active path.

- **Track A — full `emdi` loads under Shinylive.** Use the standard toolkit. **Adopted.**
- **Track B — implement a lean estimation core.** The application needs only area-level FH and FH-ME. Implement those two estimators directly against Wasm-safe dependencies (`stats`, `nlme`, `MASS`) following the published algorithms. Smaller bundle, faster load, more code to test. Documented fallback; not adopted.
- **Track C — Shinylive is not viable.** Fall back to server-hosted Shiny for the online mode plus a portable offline bundle. Requires maintainer sign-off before adoption, because it changes the FAO hosting requirement materially. Not adopted.

**Distribution implication.** The exported bundle is 153 MB (≈65 MB webR runtime, ≈88 MB across 88 Wasm package binaries), with a cold load of roughly 30 seconds and a warm load of roughly 15 seconds, both measured served locally. The app is genuinely offline once present on a machine, but a 153 MB download is itself a burden in the low-connectivity settings this project targets. Phase 8 must treat physical-media distribution (USB) as the default path for training deployments, with the FAO website download positioned as the connectivity-permitting alternative rather than the primary one. See the updated Phase 8 scope below.

---

## A4. Data contract

The application consumes **one prepared CSV at area level**. It does not perform unit-level modelling and does not ingest microdata.

### Required columns

| Role | Description | Notes |
|---|---|---|
| `domain_id` | Unique area identifier | Character or integer; must be unique |
| `direct_est` | Direct survey estimate for the domain | Numeric |
| `direct_var` | Sampling variance of the direct estimate | Numeric, strictly positive; accept variance or standard error, with an explicit user toggle |
| `n_domain` | Achieved sample size in the domain | Optional but strongly recommended; drives shrinkage diagnostics |
| auxiliary columns | One or more numeric auxiliaries | User-assigned |

### Additional columns for the measurement-error mode

For **each** auxiliary variable used in the ME model, a corresponding column giving the **sampling variance of that auxiliary**. The application must enforce a naming convention or an explicit pairing interface — never guess the pairing.

### Out-of-sample domains

Rows with a missing `direct_est` are treated as **out-of-sample domains**. Auxiliaries must be present for them. These domains receive synthetic predictions, and the report and dashboard must flag them distinctly at every point where estimates are displayed. This is the standard agricultural SAE situation, where a survey covers a subset of districts and the census covers all of them.

### Validation rules (all must produce translated, specific messages)

- Duplicate `domain_id`
- Non-positive or missing `direct_var` for an in-sample domain
- Non-numeric values in a column assigned a numeric role
- Auxiliaries missing for out-of-sample domains
- Perfect or near-perfect collinearity among selected auxiliaries
- Fewer than roughly 15–20 in-sample domains, which is a warning about model stability rather than an error
- In ME mode: an auxiliary selected without a paired variance column
- Auxiliary variance columns that are negative, or implausibly large relative to the auxiliary's own variance across domains

---

## A5. Estimation specification

### A5.1 Standard Fay–Herriot (auxiliaries measured without error)

Use when auxiliaries come from a complete enumeration — a full population or agricultural census, or an administrative register — so that auxiliary values are treated as known constants.

- Estimation by REML by default; expose ML and other variance estimators as advanced options.
- MSE estimation and the derived CV must always be produced.
- Handle the case of an estimated random-effect variance at or near zero explicitly; it means the model has collapsed to a synthetic regression estimator and the interface must say so.

### A5.2 Fay–Herriot with measurement error (auxiliaries from a large survey)

Use when auxiliaries are themselves estimates from a large sample survey or a sample-based agricultural census, and so carry their own sampling error. Ignoring that error attenuates the regression coefficients and understates the MSE.

Implemented via `emdi::fh(method = "me")`, or the equivalent in the lean core under Track B.

**Implementation detail carried over from prior verified work against the `emdi` API — reuse it rather than rediscovering it:**

- The `Ci` array must be built with dimension order **`(p+1) × (p+1) × m`**, where `p` is the number of auxiliaries and `m` the number of domains.
- The intercept requires **explicit padding at position `[1, 1, i]`**.
- Off-diagonal entries are **zeros populated by construction**, not left as `NA`.

Getting this wrong produces estimates that run without error and are quietly incorrect, which is the exact failure mode principle 1 forbids.

### A5.3 The user-facing choice

The user selects between the two modes through a single clear question, phrased in survey-practitioner language rather than statistical jargon, along the lines of: *Where do your auxiliary variables come from? A complete census or administrative register (values known exactly) / A sample survey or sample-based census (values are themselves estimates)*. Selecting the second option reveals the auxiliary-variance pairing interface.

### A5.4 Out of scope for v1

v1 shipped without unit-level models, spatial FH (SEBLUP), robust FH, M-quantile, and semi-parametric extensions. The estimation module is structured so that adding a method later requires registering it, not rewriting the pipeline.

### A5.5 Spatial Fay–Herriot (SEBLUP) — post-v1 extension, in progress

On the evidence of the merged feasibility spike (`docs/spatial-spike/`), SEBLUP is being added as a registered estimation method after v1, staged phase by phase in the **Part B addendum — SEBLUP build plan** below. Two spike findings are binding on that build and on every layer that touches a spatial fit:

- **The out-of-sample / no-MSE reality is a defining property, not a caveat.** For out-of-sample domains the spatial model returns a purely synthetic regression point estimate (Xβ, no spatial borrowing) and **no MSE at all** — analytical gives none, and the bootstrap returns none after ~100 s of WASM compute. An out-of-sample spatial estimate must therefore **never** be dressed in the quality apparatus of an in-sample one: no CV, no quality class, no publishable/not-publishable verdict, because it has no MSE to compute them from. The estimation result contract carries, per domain, an explicit "in-sample, with MSE" vs "out-of-sample, point estimate only, no MSE" distinction that every downstream layer must respect and surface. The mandatory test fixture for this extension is a spatial fit **with** out-of-sample domains, asserting the out-of-sample domains carry no MSE and are surfaced as such — the A11 ME-plus-out-of-sample intersection discipline applied to the spatial axis.
- **SEBLUP + measurement error is permanently out of scope (undeployable).** `emdi` refuses the combination (`method="me"` with `correlation="spatial"`) with an explicit guard, not a silent drop, and no published reference exists to validate a custom frequentist combined estimator against — so per principle 1 it cannot ship as a trusted estimator. The app treats "spatial" and "measurement error" as two axes whose combined cell is **blocked with a clear, translated message offering the two valid alternatives**, never silently degraded to one. It is documented as a known limitation, not a roadmap promise; a future published, validated combined estimator would be a fresh spike, not a resumption of this build.

A third invariant is operational rather than methodological: **the spatial weights matrix W must be aligned to the data by `domain_id`, never by row position.** A W whose row/column order does not match the data order produces plausible, wrong spatial estimates with no error raised — the same silent-wrong-numbers shape as the Phase 7 gamma-subset bug. W is built and carried keyed to `domain_id`, alignment is asserted at estimation time, and a test must confirm that a deliberately permuted W fails.

**Implementation details carried over from Phase S2's verified work against the `emdi` API — reuse them rather than rediscovering them:**

- **`emdi::fh()` accepts only `method = "reml"`/`"ml"` when `correlation = "spatial"`.** The adjusted Li-Lahiri/Yoshimori-Lahiri variants (`amrl`/`ampl`/`amrl_yl`/`ampl_yl`) — valid for the standard model — are refused by `emdi` itself with an explicit guard for the spatial model. Verified empirically, not assumed: `sae_estimation_config$spatial_variance_methods` is deliberately narrower than `standard_variance_methods`, and `fit_fh_spatial()` refuses the excluded variants with its own translated message before `emdi` ever sees them, mirroring the SEBLUP+ME refusal pattern.
- **A near-zero random-effect variance does not converge to a graceful "collapsed" state for the spatial model.** Unlike the standard model, driving `sigmau2` toward `sae_estimation_config$sigmau2_collapse_ratio`'s boundary hits a genuine LAPACK singularity (verified across several constructions: shrinking the true signal, and separately scaling sampling variance up by orders of magnitude) rather than a converged, flagged result — the spatial correlation parameter becomes unidentifiable exactly at that boundary. `fit_fh_spatial()` surfaces this as a translated `fh_spatial_non_convergence` error rather than a raw LAPACK message; the collapse-detection code path is retained (harmless, and may still trigger on some other data shape) but should not be assumed reachable in the way it is for the standard model.
- **`emdi::combine_data()`'s row order is locale-dependent, and a fixture that keys a positional matrix to it inherits that fragility even though the production dispatch path does not.** A CI failure (RSPM noble vs a Windows dev machine) traced two S2 correctness tests moving in lockstep to a single cause: `combine_data()` is implemented via base `merge(..., all = TRUE)`, which sorts its result by the `Domain` join key using the process's `LC_COLLATE` locale. `eusilcA_popAgg`/`eusilcA_smpAgg`'s `Domain` is a factor of accented, hyphenated Austrian district names (e.g. "Bruck-Mürzzuschlag" vs "Bruck an der Leitha"), and that pair's collation order genuinely differs across locales — verified directly by forcing `LC_COLLATE` to several values on one machine and observing `combine_data()`'s row order change, and by confirming `emdi`'s own R source (`FH.R` and every file it calls into for the spatial fit, plus the bundled `eusilcA_*` datasets) is byte-identical across the two `emdi` versions involved, ruling out a package-version explanation. The published-example test (`tests/testthat/test-estimate-fh-spatial.R`) keyed `eusilcA_prox`'s dimnames to `combined_data$Domain`'s runtime order, which silently relabels the same matrix differently per environment — Invariant 3's exact failure shape, introduced by the fixture rather than the dispatch path (`align_weights_to_data()` never sorts; it only `match()`es by identifier, so production is unaffected). The fix: `?eusilcA_prox` documents its true, fixed correspondence as the domains of `eusilcA_smpAgg` in `eusilcA_smpAgg`'s own stored row order, which is identical to `levels(eusilcA_popAgg$Domain)` — fixed at `.rda` serialisation time, unaffected by locale. Keying the fixture to that anchor instead was verified to reproduce identical coefficients and spatial correlation under four distinct `LC_COLLATE` settings, even though `combined_data$Domain`'s own merge order verifiably differs from that anchor under two of the four. **Any test fixture that labels a positional matrix (a proximity matrix, a precomputed W) from a merged/joined data frame must anchor the labelling to a fixed, serialisation-time order, never to a runtime merge's row order, and that anchor must be verified — not assumed — against the matrix's documented true correspondence before any expected value is set.**

**Findings carried over from Phase S3 (spatial diagnostics and selection) — reuse them rather than rediscovering them:**

- **Moran's I is the diagnostic that justifies the spatial model, computed on both the direct estimates and on OLS regression residuals against the currently mapped auxiliaries — deliberately not requiring any Fay-Herriot fit to already exist**, since the whole point is to help decide whether to run the spatial model in the first place. Built via `spdep::mat2listw()` on the stored `W` matrix directly (neither `build_spatial_weights()` nor the precomputed-W upload path retains the underlying `spdep` neighbour/`nb` list) — verified under native R; **not separately spike-verified under WASM**, flagged for Phase S6 re-verification alongside `spdep::dnearneigh()`, which carries the identical caveat for the same reason. `spdep::moran.test()` is called with `alternative = "two.sided"`, deliberately overriding its own one-sided `"greater"` default, so that significant *negative* spatial autocorrelation is also correctly recognised rather than silently reported as "not significant".
- **The residual-based selection-criterion family (section A6) extends unchanged to the spatial model, confirmed empirically (re-verified independently against `emdi`'s own `eusilcA` published example, not only the feasibility spike's simulated data):** `fit$model$fitted` is exactly the regression `Xβ` for a spatial fit too (`max|fitted - Xb| = 0`), and the spatial fit's `model_select` is `loglike, AIC, BIC, AdjR2, FH_R2` — **no `KIC`** — so `compute_criterion()` needed only one change (adding `"fh_spatial"` alongside `"fh_standard"` to the native-`model_select` branch); the existing `native_col %in% names(ms)` guard already falls through to the residual-based family for `"kic"` against a spatial fit with no special-casing.
- **`fit_fh_spatial()`'s `emdi` fit object carries no `$gamma` at all (`NULL`, not merely a differently-shaped one)**, unlike the standard/ME fits `R/fct_diagnostics.R`'s `extract_in_sample_fit_quantities()` was built against. Wiring the spatial model into Selection/Estimation (Phase S3) therefore made the Diagnostics/report/dashboard views newly *reachable* with a spatial result for the first time — calling `run_diagnostics()` on one would not fail loudly, it would silently produce a mismatched-length `gamma`-derived vector and propagate wrong numbers downstream, exactly what principle 1 forbids. `mod_diagnostics_server()` therefore refuses a converged `method == "fh_spatial"` result with a clear, translated "not yet available" message rather than calling `run_diagnostics()` at all; `mod_report_server()`/`mod_dashboard_server()` need no separate guard, since both already treat a `NULL` diagnostics reactive as their own "not ready" state. **This refusal is a stopgap, not Phase S4's design** — Phase S4 must build `extract_in_sample_fit_quantities()`'s spatial-model equivalent (and everything A7/A8 require of it) properly, at which point this guard is removed rather than extended.

---

## A6. Automatic auxiliary variable selection

### Requirements

- **Default criterion: a residual-based conditional information criterion, computed identically across both estimation modes.** Phase 4 established empirically that emdi's own criteria cannot satisfy this section's requirements: the Marhuenda et al. (2014) bootstrap conditional AIC is far too slow to use per candidate in a search (~27s for a single fit at recommended bootstrap settings), and emdi computes no likelihood-based criteria at all for the ME model, because Ybarra-Lohr is fit by method of moments and has no likelihood to base an AIC on. A consistent cross-mode criterion is therefore a precondition for the cross-mode comparison this section requires — comparing standard-mode marginal AIC against ME-mode adjusted R² would be methodologically incoherent even where both are available. The app uses a single method-agnostic criterion family (residual-based AIC / BIC / KIC / adjusted R²) computed from quantities present in the uniform estimation result object in both modes, using emdi's regression fitted values (not the EBLUP — see the note below). This is labelled in the interface as a conditional-residual-based criterion, and does not claim exact correspondence to the Marhuenda bootstrap formula. Where standard mode has emdi's own marginal criteria available, they may be surfaced, but the criterion used for cross-mode comparison and for ME-mode selection is the residual-based family.
- Search strategy: stepwise (forward, backward, and both) for larger candidate sets, with exhaustive best-subset search offered when the candidate count is small enough to make it tractable.
- **The full selection path must be recorded and displayed** — every candidate model considered, its criterion value, and the variable added or removed at each step. This is a training tool and the selection must be inspectable, not a black box.
- The user may **force-include** or **force-exclude** specific auxiliaries. Force-included variables are never dropped by the search.
- Guard against selecting more auxiliaries than the domain count can support. Enforce a configurable ceiling and warn well before it is reached.
- **Selection residual must use the regression fitted values, not the EBLUP.** Phase 4 found that using the EBLUP residual (direct_est − model_est) for selection collapses to the empty model whenever the random-effect variance is large relative to the sampling variance, because the EBLUP sits close to the direct estimate regardless of which auxiliaries are in the model, so the criterion barely responds to the auxiliary set. Selection criteria must be computed from the synthetic regression fitted values, which do respond to the auxiliary set. This is not a tuning choice; the alternative silently defeats selection.

### Selection under measurement error

Variable selection in the ME model is materially subtler than in the standard model, because a strong auxiliary measured with large error can perform worse than a weaker auxiliary measured precisely. Requirements:

- Run selection **within** the ME model rather than selecting on the standard model and then switching.
- Display, for each candidate auxiliary, the ratio of its mean sampling variance to its between-domain variance — the practical signal-to-noise measure that determines whether it is worth including.
- Where a variable is selected under one mode and rejected under the other, surface that contrast explicitly. It is one of the most instructive things a trainee can see.

---

## A7. Diagnostic report

**Generated by a pure-R HTML report builder, not Quarto.** Phase 5 established empirically, from three independent sources, that Quarto/Pandoc rendering cannot run inside this application's own runtime: Track A (section A3) is client-side WebAssembly with no server, and `rmarkdown::render()`/`quarto::quarto_render()` both shell out to a Pandoc executable as a subprocess, which a WASM sandbox cannot spawn. Pandoc has a separate standalone WASM build, but it has never been integrated with webR for this use case, and — independently of that gap — it cannot produce PDF output at all, so it would not have solved the requirement even if wired up. Posit's own documentation is explicit that the standard server-side `rmarkdown::render()` reporting pattern does not work under Shinylive. The report is therefore built as a self-contained HTML document directly in R (`htmltools`, no Pandoc/Quarto dependency at runtime; plots embedded as inline SVG or base64), and exported to **PDF via the browser's native print-to-PDF**, using a dedicated print stylesheet, rather than via Quarto/LaTeX rendering. This remains fully bilingual, self-contained, offline-capable, and reproducible from the input CSV plus the exported settings file — only the rendering technology named in earlier phase planning has changed. `docs/METHODS.md` should record this alongside the A6 criterion note as a methodology decision, not just an implementation detail.

### Contents

1. **Run metadata** — file name, row and domain counts, mode selected, date, application version, and a hash of the input file.
2. **Data summary** — in-sample and out-of-sample domain counts, achieved sample sizes, distribution of direct estimates and their CVs.
3. **Selection path** — the full table of candidate models with criterion values, and the final model with justification.
4. **Model output** — coefficients with standard errors and significance, estimated random-effect variance, and the share of variance explained.
5. **Model diagnostics** — normality of standardised realised residuals and random effects (QQ plots, Shapiro–Wilk), residuals against fitted values, and Cook's distance or an equivalent influence measure to identify domains driving the fit.
6. **Bias diagnostic** — the standard SAE check: regress direct estimates on model estimates, and test whether the slope differs from 1 and the intercept from 0. Present the scatter alongside the 45-degree line.
7. **Efficiency diagnostic** — CV of the model estimates against CV of the direct estimates, per domain and in aggregate; the RRMSE comparison; and the percentage reduction in CV achieved.
8. **Shrinkage behaviour** — model estimates against direct estimates by domain sample size, showing that small domains shrink more towards the model prediction. This is the single most useful teaching plot in the report.
9. **Quality classification** — every domain classified against configurable CV thresholds. Suggested defaults, presented as adjustable rather than authoritative: **CV ≤ 20 percent** publishable, **20–33 percent** publish with caution, **> 33 percent** not recommended for publication.
10. **Warnings and limitations** — every warning raised during the run, restated in plain language, plus a standing note that out-of-sample estimates rest entirely on the model.

### Non-negotiable

If the bias diagnostic fails or the efficiency gain over direct estimation is negligible, the report must **open** with that finding rather than bury it.

---

## A8. Quality-check dashboard

Built with `bslib`. Interactive, offline-capable, and covering the same evidence as the report in an explorable form.

### Required views

- **Estimates table** — domain, direct estimate, model estimate, MSE, CV, quality class, and in-sample or out-of-sample flag. Sortable, filterable, and exportable to CSV.
- **Direct against model scatter** — with the 45-degree line, point size by sample size, and hover identifying the domain.
- **CV comparison** — direct CV against model CV per domain, with the improvement region shaded.
- **Ranking stability** — how domain rankings change between direct and model estimates. Policy users rank areas, so this matters more than it first appears.
- **Shrinkage plot** — as described in A7.8.
- **Residual diagnostics** — QQ and residual plots, with outlying domains clickable and identifiable.
- **Flagged domains panel** — an automatically populated list of domains that are out-of-sample, exceed the CV threshold, are high-influence, or show a large divergence between direct and model estimates, each with a plain-language explanation of why it was flagged.
- **Optional map** — a choropleth of estimates and CVs, conditional on the user supplying a boundary file. **Optional, and gated behind Phase 0's outcome**, since mapping is precisely where the heavy spatial dependencies live. If Track B is adopted, either use a lightweight rendering path or defer mapping to a later version.

---

## A9. Localisation

- `shiny.i18n` with a single translation JSON as the source of truth.
- Coverage extends to interface labels, tooltips, help text, **validation and error messages**, dashboard axis labels and legends, report headings and narrative text, and exported column names.
- The language toggle is visible at all times and switches without losing application state.
- **No hard-coded user-facing strings anywhere in the codebase.** A CI check must fail the build on any bare string literal in a UI position.
- French is a first-class language, reviewed by a French-speaking statistician before release, and not a machine translation of the English.

---

## A10. Repository structure

```
SAE_Implementor/
├── CLAUDE.md
├── README.md
├── LICENSE
├── app.R
├── R/
│   ├── mod_upload.R
│   ├── mod_mapping.R          # column-role assignment
│   ├── mod_validate.R
│   ├── mod_method.R           # census vs survey auxiliary choice
│   ├── mod_selection.R
│   ├── mod_estimate.R
│   ├── mod_diagnostics.R
│   ├── mod_dashboard.R
│   ├── mod_report.R
│   ├── mod_spatial.R           # spatial input (coordinates -> W); Phase S1, A5.5 -- see docs/SEBLUP-PLAN.md
│   ├── fct_estimate.R         # estimation method registry (Phase 3, A5.4)
│   ├── fct_fh.R               # standard FH
│   ├── fct_fh_me.R            # FH with measurement error
│   ├── fct_fh_spatial.R        # SEBLUP; Phase S2 -- see docs/SEBLUP-PLAN.md
│   ├── fct_selection.R
│   ├── fct_diagnostics.R       # A7 diagnostic computations, independent of rendering (Phase 5)
│   ├── fct_report.R            # pure-R HTML report builder, no Quarto/Pandoc at runtime (Phase 5, see A7)
│   ├── utils_parse.R           # CSV encoding/delimiter detection (Phase 2)
│   ├── utils_validate.R
│   └── utils_spatial.R         # spatial weights matrix W: construction, domain_id alignment, validation (Phase S1, A5.5)
├── inst/
│   ├── i18n/translations.json
│   ├── report/print.css        # print stylesheet driving the browser's print-to-PDF export (Phase 5)
│   └── extdata/               # bundled example datasets
├── tests/
│   ├── testthat/
│   └── shinytest2/
├── docs/
│   ├── PHASES.md              # if Part B is split out
│   ├── METHODS.md             # methodological notes and references
│   ├── SEBLUP-PLAN.md         # paste-ready session openers for the Part B addendum SEBLUP build
│   ├── spatial-spike/         # merged SEBLUP feasibility spike (evidence base for the SEBLUP build)
│   └── USER-GUIDE-EN.md / USER-GUIDE-FR.md
├── deploy/
│   ├── export_shinylive.R
│   └── offline_launcher/
├── tools/                      # CI guardrail scripts (Phase 1/2/3)
│   ├── check_hardcoded_strings.R
│   ├── check_translation_coverage.R
│   ├── ci_dependencies.R       # single declared-package list, used by CI and by the check below
│   └── check_declared_dependencies.R
└── .github/workflows/
```

---

## A11. Testing standards

- **Unit tests (`testthat`)** for every function in `R/fct_*.R` and `R/utils_*.R`. Estimation functions must be tested against **known published results** — reproduce a worked example from the literature or from `emdi`'s own documentation and assert agreement to a stated tolerance.
- **A dedicated FH-ME correctness test** asserting the `Ci` array structure specified in A5.2: dimensions, intercept padding position, and off-diagonal zeros.
- **A degenerate-case suite**: zero random-effect variance, a single auxiliary, all domains out-of-sample, one in-sample domain, perfectly collinear auxiliaries, and extreme sampling variances.
- **End-to-end tests (`shinytest2`)** covering at minimum: upload through to report export in standard mode; the same in ME mode; the language toggle mid-session; and rejection of a malformed CSV with the correct translated message.
- **End-to-end tests must run against a freshly started application process, not a long-lived development server left running across changes.** Phase 1 found a real per-session defect — shared mutable state in an R6 object masking a translation initialisation-order bug — that was invisible against a long-running dev server and only surfaced against a genuinely fresh process. "Passes against my dev server" is not sufficient evidence that a feature works; only a fresh-process shinytest2 run is. Where a bug's visibility depends on process lifetime, treat the fresh-process result as authoritative.
- **Transitive runtime dependencies of rendering and export paths must be verified against the actual WASM build, not only the native test environment — the declared-dependency check does not cover them.** Phase 8 found that report generation crashed under the exported WASM build for want of `textshaping`, a hard requirement of `svglite`'s text rendering that is only a `Suggests` of `systemfonts`: nothing in the code references it directly, so the static dependency scan never bundled it, and every native test passed because it happened to be installed locally. The declared-dependency guardrail cannot catch this class, because it checks that used-and-referenced packages are declared, whereas this is a transitive requirement pulled in at render time by another package. The only reliable check is exercising the full render/export path against the actual shinylive/WASM build. Therefore: any change touching report generation, plot rendering, or file export must be verified end-to-end on a fresh WASM export before release, not only in native R. Where a transitive runtime dependency is discovered this way, add it explicitly to the declared list so the bundle includes it deterministically rather than by the accident of what the export scan happens to pick up.
- **Every server-driven UI state must be tested before its triggering input exists, not only after.** Phase 2 found a real bug — `mod_upload_server`'s `parsed()` used `shiny::req()`, which fails silently rather than returning `NULL`, leaving the validation panel permanently blank before any file was uploaded — invisible to every automated test because all of them immediately supplied a file. The same failure mode as the Phase 1 evaluation-order bug: a state a test suite never visits is a state that isn't actually tested. For any reactive chain, write at least one test against its genuine idle state — before the file is chosen, before the role is mapped, before the button is clicked — not only its happy path.
- **The ME-plus-out-of-sample combination must be a first-class test fixture everywhere the two interact, because it is the project's primary use case, not an edge case.** Phase 7 found a Phase 5 diagnostic bug (the ME model's gamma vector was not subset to in-sample domains, mis-recycling and corrupting the standardised-random-effects check) that every Phase 5 test passed over, because the Phase 5 ME fixture contained no out-of-sample domains. Standard mode with out-of-sample, and ME mode without out-of-sample, were both covered; the intersection — ME mode WITH out-of-sample domains — was not, and that intersection is exactly the agricultural-survey scenario the tool exists to serve (a survey covering a subset of areas, census-derived auxiliaries carrying error). Rule: any function or view whose behaviour depends on BOTH the estimation mode AND the presence of out-of-sample domains must be tested at their intersection, not only along each axis separately. A fixture that is ME-mode-with-OOS is mandatory coverage for the estimation, selection, diagnostics, report, and dashboard layers alike.
- **Every phase must leave the test suite green.** No phase is signed off with failing or skipped tests.
- CI runs `R CMD check`-equivalent linting, the test suite, and the hard-coded-string check.

---

## A12. Conventions

- **UK English throughout**, with the Oxford comma, in code comments, documentation, commit messages, and the English interface.
- Commit messages: `[Phase N] concise imperative description`.
- Every function documented with roxygen-style comments.
- No hard-coded file paths, no hard-coded thresholds — thresholds live in a single configuration object.
- Reactivity kept explicit and modular; each Shiny module owns its own namespace and returns a reactive.

---

# PART B — PHASE PLAN

Each phase below gives a **session opener** to paste into Claude Code, the **scope**, and the **acceptance criteria**. After each phase the maintainer pastes a review report, and no subsequent phase begins without a sign-off decision.

---

## Phase 0 — WebAssembly feasibility spike

**Session opener:**
> Read CLAUDE.md. Execute Phase 0 only. Determine whether the estimation dependency chain can run under Shinylive, and recommend Track A, B, or C with evidence. Write no application code.

**Scope**
- Build a minimal Shiny application that loads the estimation dependencies and fits both a standard FH and an FH-ME model on a tiny built-in dataset.
- Export it with `shinylive::export()` and load it in a browser.
- Record precisely which packages resolve to Wasm binaries and which fail, and why.
- Measure the exported bundle size and cold-load time — both matter directly for the offline use case.
- If `emdi` fails, prototype the Track B lean core sufficiently to confirm feasibility and estimate the effort.
- Test the offline path: serve the exported folder locally, then disable networking and confirm the application still runs.

**Acceptance criteria**
- A written recommendation of Track A, B, or C, with the evidence behind it.
- A dependency table: package, Wasm availability, and fallback if unavailable.
- Bundle size and cold-load time figures.
- Confirmed offline operation, or a documented reason it failed.
- **No application code committed.**

---

## Phase 1 — Scaffolding and localisation skeleton

**Session opener:**
> Read CLAUDE.md. Phase 0 concluded Track [A/B/C]. Execute Phase 1 only: repository scaffolding, module skeletons, the i18n framework, and CI.

**Scope**
- Full directory structure per A10.
- `bslib` application shell with the navigation skeleton for every planned view.
- `shiny.i18n` wired up with the language toggle working end to end on placeholder content.
- CI workflow: lint, test, and the hard-coded-string check.
- README with the project purpose, and installation instructions for both online and offline use.

**Acceptance criteria**
- The application launches and every navigation target renders a placeholder.
- The language toggle switches all visible strings and preserves state.
- CI passes on a clean branch.
- The hard-coded-string check demonstrably fails when a bare literal is introduced, and passes when it is removed.

---

## Phase 2 — Data intake, column mapping, and validation

**Session opener:**
> Read CLAUDE.md. Execute Phase 2 only: CSV upload, column-role assignment, and the full validation suite per section A4.

**Scope**
- CSV upload with encoding and delimiter detection, and a preview of the parsed file.
- Column-role assignment interface, with sensible automatic guesses that the user can override.
- The variance-or-standard-error toggle for `direct_var`.
- The census-versus-survey auxiliary mode selector per A5.3, revealing the auxiliary-variance pairing interface in ME mode.
- Every validation rule in A4, each with a specific translated message.
- Out-of-sample domain detection and reporting back to the user.

**Acceptance criteria**
- Every validation rule has a unit test with a fixture that triggers it.
- Every message exists in both English and French.
- A valid file produces a clean validated data object; an invalid file produces a specific message and blocks progression.
- Out-of-sample domains are correctly detected and counted.

---

## Phase 3 — Estimation core

**Session opener:**
> Read CLAUDE.md. Execute Phase 3 only: the standard FH and FH-ME estimators, per section A5, with tests against published results.

**Scope**
- `fct_fh.R` and `fct_fh_me.R` implementing both estimators, with MSE and CV.
- Correct handling of out-of-sample domains, of a zero or near-zero random-effect variance, and of estimation failure to converge.
- A registry pattern so that further methods can be added without rewriting the pipeline.
- Progress feedback in the interface is mandatory, not discretionary. Phase 0 measured cold-load and estimation cycles in the 15–30 second range under WebAssembly. Any estimation or selection step with no visible progress indicator for more than two or three seconds is a Phase 3 defect, not a polish item.

**Acceptance criteria**
- Both estimators reproduce a published worked example to a stated tolerance.
- The FH-ME `Ci` structure test from A11 passes.
- The entire degenerate-case suite passes.
- Every failure mode produces a translated message rather than a raw R error.
- No user-facing operation runs for more than three seconds without a visible progress indicator.

---

## Phase 4 — Automatic auxiliary selection

**Session opener:**
> Read CLAUDE.md. Execute Phase 4 only: automatic auxiliary variable selection per section A6, including the visible selection path.

**Scope**
- Selection criteria and search strategies per A6.
- Force-include and force-exclude controls.
- The selection path recorded as a structured object and rendered as an inspectable table.
- Selection running within the ME model when ME mode is active.
- The signal-to-noise display for each candidate auxiliary in ME mode.
- The auxiliary-count ceiling and its warning.

**Acceptance criteria**
- Selection returns the known-correct model on a constructed dataset with a planted true model.
- The selection path is complete and matches the criterion values recomputed independently.
- Force-include and force-exclude are respected in every search strategy.
- Selection under ME mode demonstrably differs from selection under standard mode on a fixture designed to expose the difference.

---

## Phase 5 — Diagnostics and report

**Session opener:**
> Read CLAUDE.md. Execute Phase 5 only: the diagnostic computations and the bilingual Quarto report per section A7.

**Scope**
- All diagnostic computations in `fct_diagnostics.R`, independent of any rendering.
- The Quarto template, bilingual, exporting to HTML and PDF.
- The quality classification against configurable thresholds.
- The settings export enabling reproduction of a run.
- The rule that a failed bias diagnostic or negligible efficiency gain leads the report.

**Acceptance criteria**
- Every diagnostic in A7 is computed and tested.
- The report renders in both languages and both formats without manual intervention.
- The report is self-contained and opens correctly on a machine with no internet.
- A fixture with a deliberately poor model produces a report that leads with the failure.

---

## Phase 6 — Quality-check dashboard

**Session opener:**
> Read CLAUDE.md. Execute Phase 6 only: the interactive dashboard per section A8.

**Scope**
- Every required view in A8.
- The flagged-domains panel with plain-language explanations.
- CSV export of the estimates table.
- The optional map, subject to the Phase 0 outcome.

**Acceptance criteria**
- Every view renders correctly for standard mode, ME mode, and datasets containing out-of-sample domains.
- All axis labels, legends, and tooltips are localised.
- The flagged-domains panel correctly identifies planted problem domains in a test fixture.
- Interaction remains responsive on a dataset of at least 200 domains under WebAssembly.

---

## Phase 7 — Test data and training materials

**Session opener:**
> Read CLAUDE.md. Execute Phase 7 only: bundled example datasets and the bilingual user guide.

**Scope**
- At least three bundled example datasets, documented and reproducible: a clean census-auxiliary case; a survey-auxiliary case with auxiliary variances and out-of-sample domains; and a deliberately problematic case where diagnostics fail, for teaching purposes.
- A codebook for each.
- Bilingual user guide covering data preparation, running the application, and interpreting the diagnostics.
- A short training-exercise sheet suitable for course use.

**Acceptance criteria**
- Each dataset loads and runs to a complete report without manual fixes.
- The problematic dataset demonstrably triggers the diagnostic warnings it was built to trigger.
- The user guide exists and is complete in both languages.

---

## Phase 8 — Packaging and deployment

**Session opener:**
> Read CLAUDE.md. Execute Phase 8 only: Shinylive export, the offline bundle, and the FAO hosting package.

**Scope**
- `deploy/export_shinylive.R` producing the static build reproducibly.
- The offline launcher: a zip containing the static build plus a local static-server launcher and plain-language instructions, in both languages, for Windows at minimum.
- Distribution strategy reflecting the Phase 0 bundle-size finding (153 MB). The offline package must be designed for USB / physical-media handout at training events as the default path, not only as a website download. Document a simple duplication workflow for a training coordinator preparing multiple USB drives ahead of a course. The FAO website download remains available for participants with adequate connectivity, but is not assumed to be the primary distribution channel.
- A GitHub Actions workflow building and publishing the static site.
- A handover note for the FAO web team specifying exactly what to host and any server configuration required.
- A full offline acceptance test on a machine with networking disabled.

**Acceptance criteria**
- The offline zip runs end to end — upload, estimate, dashboard, and report export — on a machine with no internet connection.
- The static build deploys and runs from a plain static host.
- Cold-load time is documented and acceptable for the target environment.
- A documented, tested procedure for preparing offline training media from the exported build, independent of the website.
- Version tagged, release notes published.

---

## Review report template

The maintainer pastes this after each phase; Claude Code responds with a sign-off decision.

```
PHASE N REVIEW
Branch:
Merged to main: yes / no
Tests: passing / failing (detail)
CI: passing / failing
Acceptance criteria met: list each, met / not met
Deviations from CLAUDE.md:
Open issues:
Notes:
```

Sign-off responses are limited to: **PROCEED**, **PROCEED WITH CONDITIONS** (conditions stated explicitly), or **DO NOT PROCEED** (remediation stated explicitly).

---

## References

- Fay, R. E. and Herriot, R. A. (1979). Estimates of income for small places: an application of James–Stein procedures to census data. *JASA* 74, 269–277.
- Rao, J. N. K. and Molina, I. (2015). *Small Area Estimation*, 2nd edition. Wiley.
- Ybarra, L. M. R. and Lohr, S. L. (2008). Small area estimation when auxiliary information is measured with error. *Biometrika* 95(4), 919–931.
- Torabi, M., Datta, G. S. and Rao, J. N. K. (2009). Empirical Bayes estimation of small area means under a nested error linear regression model with measurement errors in the covariates. *Scandinavian Journal of Statistics* 36, 355–369.
- Arima, S., Datta, G. S. and Liseo, B. (2015). Bayesian estimators for small area models when auxiliary information is measured with error. *Scandinavian Journal of Statistics* 42, 518–529.
- Kreutzmann, A.-K. et al. The R package `emdi` for estimating and mapping regionally disaggregated indicators. *Journal of Statistical Software*.
- FAO / Global Strategy (2015). *Spatial Disaggregation and Small-Area Estimation Methods for Agricultural Surveys: Solutions and Perspectives*. Technical Report Series.
- Petrucci, A. and Salvati, N. (2006). Small area estimation for spatial correlation in watershed erosion assessment. *Journal of Agricultural, Biological, and Environmental Statistics* 11(2), 169–182. (SEBLUP.)

---

# PART B ADDENDUM — SEBLUP BUILD PLAN (post-v1)

Adds spatial Fay–Herriot (SEBLUP) as a registered estimation method, staged and signed off phase by phase exactly as the original Phase 0–8 build was. Cut each phase branch from `main` only after the prior phase is merged **and main's HEAD SHA is observed to contain it**. No phase begins without explicit sign-off (A2). Evidence base: the merged spike, `docs/spatial-spike/`. The three governing invariants are stated in A5.5 above and bind every phase; they are the reason this plan exists in the constitution rather than only as an operational script.

The full paste-ready session openers for each phase live in `docs/SEBLUP-PLAN.md` (pasted one at a time); the durable governance — scope and acceptance criteria — is recorded here.

### Cross-cutting rules (every phase)

- Read CLAUDE.md in full at the start of every phase, through the Phase 8 transitive-WASM-dependency rule and A5.5.
- Windows PowerShell (`;` not `&&`); no `gh` CLI; manual PRs; branch per phase cut from `main`, HEAD SHA confirmed.
- Standing testing amendments apply: fresh-process testing; initial/pre-state testing; test-environment parity (no `library()` of any package the app does not attach — fully-qualify `spdep::` and `emdi::`; the declared-dependency checker must declare `spdep`); verify render/export paths on the actual WASM build.
- Any estimator change carries a published-result correctness anchor to a stated tolerance, shown to reject a real defect (the Phase 3 discipline).
- Record deviations and findings as CLAUDE.md amendments in the same session; reconcile A10's file list with new files (`R/fct_fh_spatial.R` arrives at S2).

### Phase S1 — Spatial input and data-contract extension

**Scope.** Accept per-domain coordinates (longitude/latitude) keyed to `domain_id` (extra CSV columns or a companion coordinates file joined on `domain_id`), plus an optional pre-computed W/neighbour file. Build a row-standardised W via `spdep` (`knearneigh`→`knn2nb`→`nb2mat`, user-selectable k, or a distance band), keyed to `domain_id` throughout. Validation: isolated/no-neighbour domain (breaks the SAR model) caught with a translated message; missing coordinates; misshaped/misaligned W; a warning (not error) for source-flagged low-quality coordinates (`controle_requis`). No estimation runs. Reference fixture: `coordonnees_rgph2019_359.csv` (359 communes).

**Acceptance criteria.** W builds correctly and row-standardised from the real 359-commune coordinates and is keyed to `domain_id`; every validation rule (isolated domain, missing coordinates, misshaped/misaligned W, low-quality-coordinate warning) has a triggering fixture with a specific translated message; `spdep` is declared and the declared-dependency check passes; no estimator code touched.

### Phase S2 — SEBLUP estimator, registry integration, and the OOS/no-MSE contract

**Scope.** `R/fct_fh_spatial.R` implementing SEBLUP via `emdi::fh(correlation="spatial", corMatrix=W)`, registered through the A5.4 registry with the uniform result contract. Invariant 3: W aligned by `domain_id` at fit time; a permuted W must fail. Invariant 1: in-sample domains get analytical spatial MSE and CV; out-of-sample domains get the synthetic point estimate only, explicitly marked as carrying no MSE, with the per-domain distinction exposed on the result object; never fabricate an MSE/CV/quality class for an out-of-sample spatial domain. Invariant 2: detect and block the spatial+ME combination with a translated message offering the valid alternatives. Progress feedback per the three-second rule.

**Acceptance criteria.** SEBLUP registered and dispatched through the registry; reproduces emdi's documented spatial example (`eusilcA` spatial `fh` example) to a stated, discriminating tolerance shown to reject a permuted-W / `correlation="no"` defect; the permuted-W alignment test passes (a misaligned W fails); the spatial-with-out-of-sample fixture confirms OOS domains carry no MSE and are flagged point-estimate-only; the spatial+ME combination is blocked with a translated message; tests attach neither `emdi` nor `spdep`.

### Phase S3 — Spatial diagnostics and selection

**Scope.** Moran's I on the direct estimates and on model residuals, computed from W, with a bilingual plain-language interpretation, so a user can justify the spatial model rather than assume it. Extend Phase 4's selection-criterion family to the spatial fit (which exposes likelihood AIC/BIC as well as residual AdjR2/FH_R2 — spike D6). Method-choice UI presenting the spatial axis alongside the census/survey (ME) axis, with the spatial+ME cell blocked (Invariant 2); selection under the spatial model runs within the spatial fit.

**Acceptance criteria.** Moran's I computed and validated against an independent recomputation, interpreted bilingually; selection recovers a planted spatial model on a constructed fixture with a complete, independently-verified criterion path; the spatial+ME block is asserted in the UI layer; the spatial-with-OOS fixture stays green.

### Phase S4 — Report and dashboard: spatial results and out-of-sample honesty

**Scope.** Invariant 1 made visible. Report (A7): spatial model output, Moran's I and its interpretation, spatial diagnostics; in-sample domains carry MSE/CV/quality class; out-of-sample spatial domains presented as point-estimate-only, explicitly labelled "no uncertainty estimate available" and excluded from CV-threshold classification; verdict-leads discipline holds for the in-sample fit. Dashboard (A8): spatial estimates in table and scatter; the flagged-domains panel gives a spatial OOS domain a distinct category ("point estimate only, no MSE") with a plain-language reason; the Phase 6 choropleth renders spatial estimates with OOS domains visually distinguished. Nowhere may an out-of-sample spatial domain be shown a CV, RRMSE, or publish verdict.

**Acceptance criteria.** Report and dashboard present spatial results; out-of-sample spatial domains appear as point-estimate-only with no CV, quality class, or verdict, asserted by a fixture that checks the **absence** of that apparatus on those rows; the flagged-domains panel gives them a distinct category; the report renders on the actual WASM build.

### Phase S5 — Spatial example data and bilingual guide

**Scope.** A bundled, seeded spatial example dataset from the real Burkina Faso communes, with a companion version containing out-of-sample communes, plus a codebook documenting the spatial input and coordinate-quality caveat. Verify by running each through the actual pipeline that it produces what its codebook claims — including that the OOS version genuinely yields point-estimate-only domains with no MSE (demonstrated, not asserted). Guide and training-material updates (EN and FR, full parity): how to supply the spatial input; how to read Moran's I and decide whether the spatial model is warranted; and — stated prominently — that SEBLUP gives out-of-sample communes a synthetic point estimate with no uncertainty, so for a survey dominated by out-of-sample communes the FH-ME path may serve better. Flag uncertain French statistical terms for the A9 review.

**Acceptance criteria.** Spatial example datasets (with and without OOS) load and run and match their codebooks, the OOS one demonstrably producing point-estimate-only domains; guide and training materials updated in both languages with the OOS limitation stated prominently; uncertain French terms flagged for A9 review. (The 359-domain dataset doubles as the S6 responsiveness fixture.)

### Phase S6 — Packaging, offline re-verification, and release

**Scope.** Re-export the shinylive/WASM build including the spatial code and `spdep` as a declared dependency; confirm the declared-dependency and transitive-WASM checks pass on the actual export and the full spatial path (W construction, SEBLUP fit, Moran's I, report render) runs end to end in the exported build. Rendered-responsiveness re-check at 359 domains on the actual WASM build (a real rendered-WASM number). Full offline acceptance test on the actual bundle, network off, exercising the spatial path **and** the spatial-with-OOS path end to end with zero non-loopback requests, to the Phase 8 release-gate standard. Update the offline bundle, USB distribution docs, FAO handover note, bundle-size and load-time figures, `VERSION`, and `CHANGELOG`.

**Acceptance criteria.** The spatial path runs end to end in the exported WASM build; rendered responsiveness measured at 359 domains on the WASM build and acceptable; full offline acceptance passes for both the spatial and the spatial-with-OOS paths with zero non-loopback requests; bundle figures, `VERSION`, and `CHANGELOG` updated; existing suite green. This is the release gate for the spatial extension.

### Review cadence

After each phase, review against its acceptance criteria and record **PROCEED / PROCEED WITH CONDITIONS / DO NOT PROCEED**, exactly as the Phase 0–8 build did. Land any CLAUDE.md amendment arising from a phase before or with that phase's merge, confirming main's HEAD contains it by observed SHA.
