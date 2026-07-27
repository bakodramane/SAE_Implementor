# Phase 0 — Recommendation

## Verdict: **Track A** — full `emdi` under Shinylive.

The Phase 0 gate (CLAUDE.md A3) is passed. `emdi` and its entire transitive
dependency chain — including the spatial packages `spdep`, `sf`, and the
GDAL / GEOS / PROJ system libraries beneath them, which CLAUDE.md correctly
identified as the hardest class of dependency to compile to WebAssembly —
**already exist as precompiled Wasm binaries in the r-wasm repository, bundle
cleanly, and run correctly in the browser.**

We do not have to reimplement the estimators, and we do not have to abandon
Shinylive. Adopt Track A.

## Evidence

1. **Every package resolves to Wasm.** Direct query of the r-wasm binary index
   (`repo.r-wasm.org`, R 4.5 tree) confirms binaries for `emdi` 2.2.3, `sf`
   1.1-0, `sp` 2.2-1, `spdep` 1.4-2, `s2`, `units`, `wk`, `classInt`, and the
   rest of the closure. Nothing is missing. See
   [DEPENDENCIES.md](DEPENDENCIES.md).

2. **The export succeeds.** `shinylive::export()` resolved `emdi`'s full
   dependency closure, downloaded and bundled **88 Wasm packages**, and wrote a
   complete static site. (One local-toolchain snag — a missing `S7` package
   causing `$ operator is invalid for atomic vectors` — was diagnosed as
   version skew and fixed with `install.packages("S7")`; it is not a Wasm
   blocker. Recorded for the Phase 8 build notes.)

3. **Both estimators run in the browser, correctly.** The spike app fitted a
   standard FH (REML) and an FH-ME (Ybarra–Lohr) model under webR and rendered
   coefficients **bit-identical to native R**:

   | | Native R 4.5.0 | webR (browser) |
   |---|---|---|
   | Std FH — (Intercept) | 6916.462 | 6916.462 |
   | Std FH — Cash | 0.3441465 | 0.3441465 |
   | Std FH — MTMED | 16254.41 | 16254.41 |
   | Std FH — σ²ᵤ | 1 461 235 | 1 461 235 |
   | FH-ME — (Intercept) | 0.000908531 | 0.000908531 |
   | FH-ME — Cash | 1.507169594 | 1.507169594 |
   | FH-ME — σ²ᵤ | 42 938 143 | 42 938 143 |

   The FH-ME `Ci` array was built to the CLAUDE.md A5.2 contract —
   `(p+1)×(p+1)×m`, intercept slot `[1,1,i]` left at zero, off-diagonals zero
   by construction — and verified (`dim = 2 2 94`, `Ci[1,1,1]=0`,
   `Ci[1,2,1]=0`, `Ci[2,2,1]=Var_Cash[1]`).

4. **Offline operation is confirmed, twice over.** (a) A full network capture
   during load-and-compute shows **100 % of requests go to loopback**
   (`127.0.0.1`) — nothing to any CDN or `r-wasm.org`. (b) Stronger: after the
   service worker had cached the runtime, we **stopped the static server
   entirely** (connections actively refused) and reloaded — the app booted from
   scratch and re-fitted both models under Wasm with no server and no network.
   See [OFFLINE-TEST.md](OFFLINE-TEST.md).

5. **The figures are acceptable for the use case.** 153 MB bundle; ~30 s cold
   load to computed results on capable hardware, served locally; ~15 s warm.
   See [PERFORMANCE.md](PERFORMANCE.md).

## Trade-offs of Track A

**In favour (why we are choosing it):**

- Zero estimation code to write, test, and maintain against published results.
  We inherit `emdi`'s validated FH and FH-ME, its MSE estimators (analytical
  and jackknife), and its diagnostics.
- Keeps `emdi`'s plotting/diagnostic helpers and the door open to the optional
  choropleth map (A8) with no extra dependency work.
- Fastest route to a working Phase 1.

**Against (what we accept):**

- **Bundle size.** 153 MB unpruned is heavy for poor-connectivity training
  rooms. Mitigated by the offline zip (a one-time transfer, e.g. USB stick) and
  by Phase 8 trimming (dev-deps + optional spatial chain → est. ~90–100 MB).
- **Cold-load / compute speed.** webR is single-threaded and slower than native
  R; the FH-ME jackknife over many domains is the pinch point. This makes the
  Phase 3 progress-feedback requirement (A5-Phase-3) non-negotiable, not
  optional polish.
- **Dependency opacity.** We are downstream of `emdi`'s dependency declarations;
  it pulls in a large closure (88 pkgs, incl. build-time deps that inflate the
  bundle). We control this only by trimming at export, not at source.
- **Upstream coupling.** We depend on the r-wasm project continuing to ship a
  working `sf`/`spdep` Wasm build. Today it does. If a future `emdi` or `sf`
  release breaks the Wasm build, we are blocked until r-wasm catches up — which
  is the standing argument for keeping Track B costed as an escape hatch.

## Track B, costed (as CLAUDE.md A3 requests, even though Track A won)

Track B — a lean core implementing only area-level FH and FH-ME against
`stats` + `nlme` + `MASS` — is **not needed now**, because `emdi` loaded. We did
not build the prototype (deliverable 6 is conditional on `emdi` failing, which
it did not). But it remains attractive as a bundle-size play and as insurance
against upstream breakage, so here is the honest cost:

- **Standard FH (REML/ML).** Well-trodden. The FH model is a linear mixed model
  with a single area-level random effect and known sampling variances; REML
  estimation of σ²ᵤ is a 1-D optimisation (`optimize`/`nlminb`), EBLUP and
  analytical MSE (Prasad–Rao) are closed-form. **~1 session** to a tested
  implementation matching a published example.
- **FH-ME (Ybarra–Lohr 2008).** Materially harder: the moment/estimating-
  equation estimator, the bias-corrected MSE, and the `Ci` bookkeeping (A5.2)
  all have to be reproduced and tested against `emdi`'s own output as oracle.
  **~2–3 sessions**, including the degenerate-case and `Ci`-structure tests
  A11 already mandates.
- **Total: ~3–4 sessions** for a tested two-estimator core, versus ~0 for
  Track A. The payoff is a bundle without `sf`/`spdep`/`stringi`/`ggplot2`
  pulled by `emdi` — potentially **sub-30 MB** — and no upstream `emdi`/`sf`
  Wasm coupling.

**Recommendation on B:** do not build it now. Keep the estimation module behind
the registry pattern (A5.4) so the FH/FH-ME implementation is swappable, and
hold Track B as a documented fallback to trigger only if (a) field feedback
shows 153 MB / ~30 s is genuinely unworkable and trimming does not fix it, or
(b) an upstream Wasm break blocks us. The registry requirement makes switching
later cheap; committing to B now would spend 3–4 sessions to solve a problem we
have not yet observed.

## Changes to CLAUDE.md implied by adopting Track A

Track A is the assumption CLAUDE.md is already written around, so the changes
are small confirmations rather than rewrites:

- **A3 Phase 0 gate:** record the outcome as **Track A**. No fallback to
  server-hosted Shiny (Track C) is needed; the FAO static-hosting requirement
  stands unchanged.
- **A8 optional map:** the gate "conditional on Phase 0's outcome" is **passed
  favourably** — see below.
- **A5-Phase-3 progress feedback:** re-flag from "should" to "must". The ~30 s
  compute and the jackknife pinch point make silent freezes a real risk;
  progress reporting is now a correctness-of-experience requirement.
- **Phase 8:** add two build-notes: (i) the `S7`/version-skew export fix, and
  (ii) a bundle-trimming step (drop dev-time deps; make the spatial chain
  conditional on whether mapping ships). Add a bundle-size budget as an
  acceptance figure.
- **No change** to A4 (data contract), A5 (estimators), A6 (selection), A7
  (report), A9 (i18n). All the packages those phases need are confirmed Wasm-
  available (DEPENDENCIES.md), though `quarto` rendering under webR (A7) is the
  one remaining known-unknown and must be proven in Phase 5, not assumed.

## Does the optional choropleth map (A8) survive?

**Yes — it is technically unblocked, but keep it explicitly optional and defer
it to its phase.**

- `sf`, `sp`, `spData`, `classInt`, and `leaflet` 2.2.3 are all confirmed
  available as Wasm binaries, and `sf` (with GDAL/GEOS/PROJ) is already proven
  to bundle and load via this spike. The single hardest reason A8 hedged the
  map — "mapping is precisely where the heavy spatial dependencies live" — has
  been retired by evidence.
- **But** the map is exactly the ~25.6 MB of spatial payload. Under Track A
  that weight is *already in the bundle* because `emdi` pulls the spatial chain
  transitively — so shipping the map adds `leaflet` (2.2 MB) and little else.
  This changes the calculus: the marginal cost of the map is now small, and the
  marginal *saving* from dropping it requires also severing `emdi`'s spatial
  imports, which is a build-trim exercise, not a free switch.
- **Recommendation:** keep the map in scope as optional, plan it for Phase 6,
  and make the final ship/no-ship call there on UX and bundle-budget grounds —
  not on feasibility, which is now settled. If Track B is ever adopted, the map
  reverts to needing a deliberate lightweight rendering path (as A8 already
  anticipates).

## Bottom line

Proceed on **Track A**. The Phase 0 gate is genuinely passed with in-browser,
offline, coefficient-level evidence — not an assumption. Keep the estimation
module swappable so Track B stays a cheap fallback, treat Phase 3 progress
feedback as mandatory, and budget a Phase 8 bundle-trim. Await maintainer
sign-off before Phase 1.
