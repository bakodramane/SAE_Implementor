# Spatial-extension spike — recommendation

**Status: spike complete, awaiting maintainer sign-off. No application code
written.** Evidence: [NATIVE-BASELINE.md](NATIVE-BASELINE.md) (native R) and
[WASM-RESULTS.md](WASM-RESULTS.md) (the actual shinylive/WebAssembly build).

## Framing (why this had to be measured, not assumed)

The combined SEBLUP + Ybarra-Lohr ME estimator cannot be *assumed* to exist:
SEBLUP and ME are two independent extensions of the base Fay-Herriot model that
`emdi` exposes through separate arguments (`correlation`/`corMatrix` vs.
`method="me"`/`Ci`), resting on incompatible machinery — SEBLUP is a
likelihood/REML fit, Ybarra-Lohr is method-of-moments with no likelihood and no
spatial variant. Crucially, `emdi::fh()` accepts `correlation`, `corMatrix`,
and `Ci` in **one** signature, so the combination is *syntactically*
expressible — which is exactly why "you can pass all three" proves nothing and
the behaviour had to be tested. The single result that determines whether the
combined estimator is shippable is what `fh()` *does* when handed both
structures (D3); everything else is supporting evidence.

---

## 1. SEBLUP as a registered 4th estimation method

**Verdict: FEASIBLE WITH CAVEATS — feasible as an in-sample estimator; its
out-of-sample behaviour is a first-order design problem that must be resolved
before it is offered for the project's primary use case.**

**What works (evidence):**
- W construction from the 359 real commune coordinates via `spdep`
  (`knearneigh` → `knn2nb` → `nb2mat`, row-standardised) runs under both native
  R and the WASM build (D1).
- SEBLUP fits under WASM at 359 domains, reproducing native coefficients and
  the spatial correlation parameter to tolerance (D2) — the same native/WASM
  identity Phase 0 required of the standard and ME estimators.
- The spatial fit exposes likelihood-based `AIC`/`BIC` *and* the residual-based
  `AdjR2`/`FH_R2`, so Phase 4's residual criterion family extends to the spatial
  axis with no new machinery (D6).
- Moran's I (the diagnostic that *justifies* choosing the spatial model) runs
  under WASM from the same W (D5).
- It slots into the A5.4 registry pattern: a 4th method registration, not a
  pipeline rewrite.

**The caveat that gates it (evidence D4):** for out-of-sample domains — the
whole point of the agricultural use case — the spatial model:
- returns point estimates that are **exactly the synthetic regression `Xβ`**
  (`max|EBLUP_oos − Xβ| = 0`), i.e. **no spatial borrowing** for OOS areas, and
- returns **no MSE at all** for OOS domains, by *either* the analytical route
  *or* the parametric bootstrap (`spatialparboot`, B=50, ~112 s native / minutes
  under WASM) — emdi explicitly states OOS MSE "is [not] implemented" for the
  spatial FH model.

This collides directly with **principle 1** (never a silently wrong estimate)
and **A4/A7/A8** (every displayed estimate carries an MSE/CV; OOS estimates must
be flagged with their uncertainty). A SEBLUP result that shows OOS point
estimates with a blank CV would be exactly the kind of silently-under-warned
output the constitution forbids.

**Therefore, if SEBLUP is built, the design must (a build-phase decision, not
this spike's to make):**
1. Only offer SEBLUP when the user understands it is an **in-sample** estimator, **or**
2. For OOS domains under SEBLUP, present the synthetic `Xβ` **explicitly and
   loudly flagged as having no reliable MSE/CV** (a new, honest quality class),
   **or**
3. Disallow SEBLUP when out-of-sample domains are present, steering the user to
   standard/ME FH (which *do* return OOS analytical MSE).

Whichever is chosen, the OOS-MSE gap must be surfaced in the UI, the report, and
the dashboard — it cannot be left implicit.

---

## 2. SEBLUP + measurement error (the combined estimator)

**Verdict: NOT supported by emdi; a custom implementation could NOT meet the
project's own validation bar; DEFER as out-of-scope, do not ship in v1.**

**Evidence (D3, decisive):** `fh(method="me", correlation="spatial", Ci=…,
corMatrix=…)` does not silently drop a structure — emdi **refuses it with an
explicit guard**, verbatim: *"For the measurement error model (method = ''me''),
it is not possible to incorporate a correlation structure. Correlation must be
set to ''no''."* This is confirmed under both native R and the WASM build. So
the combined estimator is unavailable off the shelf and would require a
**custom** estimator.

**Why a custom implementation cannot be shipped to this project's standard:**
CLAUDE.md **A11** requires every estimator to be "tested against **known
published results**". Ybarra-Lohr (2008) is an *area-level, non-spatial* MoM
estimator; the spatial ME references in CLAUDE.md's bibliography —
Torabi–Datta–Rao (2009) and Arima–Datta–Liseo (2015) — are a *unit-level*
nested-error model and a *Bayesian* treatment respectively, **not** the exact
area-level frequentist SEBLUP + Ybarra-Lohr combination. To the best of the
evidence gathered here, **no standard published worked example exists for the
exact combined area-level spatial + Ybarra-Lohr MoM estimator.** Without such a
reference, a hand-rolled combined estimator could not be validated against a
known result, and A11 forbids shipping an estimator that cannot be. Per
principle 1, that settles it: **SEBLUP+ME is deferred as experimental and is
not a v1 (or near-term) deliverable.** If it is ever pursued, it needs a
methodological track of its own — deriving and *publishing* the estimator and
its MSE — before any code, not the reverse.

---

## 3. Data-contract extension (concrete enough to design A4 against)

Spatial mode needs the domain **geometry** in addition to the existing A4
columns. Recommended contract:

**Primary path — coordinate columns (matches the Burkina data):**
- New **optional numeric roles** `longitude`, `latitude`, required for **every**
  domain (including out-of-sample ones) when spatial mode is selected.
- A **neighbour-structure parameter**: k for k-nearest-neighbours (default k≈5,
  as used here) or a distance-band threshold. The app builds W internally via
  `spdep` and row-standardises it.

**Alternative path — pre-computed W upload:**
- An optional **m × m weights matrix** uploaded as CSV, ordered to match
  `domain_id`. Serves users who already have a contiguity/topology-based W
  (e.g. from polygon adjacency) rather than point coordinates.

**Hard rules the contract must encode (from D4):**
- When out-of-sample domains are present, **W must be subset to the in-sample
  domains** (in-sample-first ordering, then re-standardised) — the app must do
  this internally; emdi errors on a full-size W with OOS present.
- **Coordinate-quality warning:** the `controle_requis` flag (43/359 here) marks
  lower-quality coordinates that materially affect W; the app should surface a
  validation warning when flagged coordinates participate in W, consistent with
  A4's "never produce a silently wrong estimate" stance.
- New validation rules (A4): coordinates present for all domains in spatial
  mode; W (if uploaded) square, m×m, ordered to `domain_id`, no NA; k less than
  the in-sample domain count.

**Method-choice UI (A5.3 style):** spatial mode is a third answer to the
existing "where do your auxiliaries come from" flow, or a separate
"model structure" toggle — a build-phase UX decision. Note the two axes do
**not** compose (D3), so the UI must prevent selecting spatial + measurement
error together, with a translated explanation of why.

---

## 4. Bundle-size / dependency impact

**No new package, and effectively zero bundle-size impact.** W construction and
Moran's I use `spdep`, and the spatial estimator is `emdi::fh` — all already in
the bundle since Phase 0/6 (the spatial chain `spdep`/`sf`/`sp`/`spData`/`s2`
was measured at ~25.6 MB and is already shipped). The **only** dependency-hygiene
change is that direct calls to `spdep::knearneigh`/`knn2nb`/`nb2mat`/`moran.test`
must add **`spdep`** to `tools/ci_dependencies.R` (it is currently present only
transitively via `emdi`), exactly as Phase 6 did for `sf` when the choropleth
first called it directly. This is a declaration change per the standing rule,
not a new download.

---

## Recommended staging (for the maintainer to decide, not to start now)

If SEBLUP is approved, a natural build order — each its own signed-off phase —
would be: (1) data-contract extension for coordinates/W + validation rules;
(2) SEBLUP method registration with the **OOS-MSE gap resolved per §1**;
(3) the Moran's I spatial-autocorrelation diagnostic; (4) selection-criterion
extension (trivial — the residual family already applies); (5) dashboard/report
updates including the honest OOS-under-spatial handling. **SEBLUP+ME is not in
this plan** — it is deferred per §2. No build phase begins without explicit
sign-off (A2).
