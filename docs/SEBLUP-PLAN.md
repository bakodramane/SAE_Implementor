# SEBLUP build plan — paste-ready session openers

Operational companion to **CLAUDE.md → Part B addendum — SEBLUP build plan**.
The constitution records the binding governance (the three invariants in A5.5,
and each phase's scope and acceptance criteria); this file holds the full,
paste-ready session opener for each phase, to be pasted **one at a time**. After
each phase, review against the acceptance criteria in CLAUDE.md and record an
explicit **PROCEED / PROCEED WITH CONDITIONS / DO NOT PROCEED** decision before
cutting the next branch.

Evidence base: the merged spike, `docs/spatial-spike/`.

## Invariants (binding on every phase — full text in CLAUDE.md A5.5)

1. **Out-of-sample / no-MSE is first-class.** An out-of-sample spatial domain is
   a synthetic point estimate with no MSE; it never carries a CV, quality class,
   or verdict. The result contract carries a per-domain in-sample-with-MSE vs
   out-of-sample-point-only distinction; the mandatory fixture is a spatial fit
   WITH out-of-sample domains asserting they carry no MSE.
2. **SEBLUP + measurement error is out of scope and stays out.** `emdi` refuses
   the combination by design; no published reference exists to validate a custom
   estimator against. The combined cell is blocked with a clear translated
   message offering the two valid alternatives — never silently degraded.
3. **W-to-data alignment by `domain_id`, never row position.** A misaligned W
   gives plausible wrong numbers with no error. W is keyed to `domain_id`,
   alignment asserted at fit time, and a permuted-W test must fail.

## Cross-cutting rules

- Read CLAUDE.md in full at the start of every phase (through the Phase 8
  transitive-WASM rule and A5.5).
- Windows PowerShell (`;` not `&&`); no `gh` CLI; manual PRs. Each phase branch
  cut from `main` only after the prior phase is merged and main's HEAD SHA is
  observed to contain it.
- Standing testing amendments throughout: fresh-process; initial/pre-state;
  test-environment parity (no `library()` of any package the app does not
  attach — fully-qualify `spdep::`/`emdi::`; declare `spdep`); verify
  render/export on the actual WASM build.
- Any estimator change carries a published-result correctness anchor to a stated
  tolerance, shown to reject a real defect.
- Record deviations/findings as CLAUDE.md amendments in the same session;
  reconcile A10's file list with new files.

---

## Phase S1 — Spatial input and data-contract extension

```
Read CLAUDE.md in full, including all amendments through Phase 8, and read
docs/spatial-spike/ for the evidence this build rests on. main contains the
merged spike and the A11 transitive-WASM amendment.

Execute Phase S1 only: extend the data contract to accept the spatial input and
build the spatial weights matrix W. No estimator changes yet. Work on branch
seblup-1-spatial-input, cut from main; confirm main's HEAD first.

PowerShell only (";" not "&&"); no gh CLI; manual PRs.

Deliverables:
1. Accept a spatial input carrying per-domain coordinates (longitude/latitude),
   keyed to domain_id — either extra columns in the main CSV or a companion
   coordinates file joined on domain_id. Also accept a pre-computed W /
   neighbour file for advanced users. The Burkina Faso file
   coordonnees_rgph2019_359.csv (359 communes, lon/lat, joined on code_commune)
   is the reference input; use it as a fixture.
2. Build a row-standardised W from coordinates via spdep (knearneigh -> knn2nb
   -> nb2mat, with a user-selectable k; or a distance band), keyed to domain_id
   throughout so W can be aligned to the data by identifier, never by position
   (Invariant 3). Fully-qualify all spdep:: calls; add spdep to the declared
   dependency list.
3. Validation for the spatial input: a domain with no neighbours (isolated /
   island) breaks the SAR model and must be caught with a clear translated
   message; coordinates missing for a domain that needs them; a W that is not
   square/aligned to the domain set; a pre-supplied W with the wrong dimension.
   Surface a warning (not an error) if any coordinate is flagged low-quality in
   the source (the BF file has a controle_requis flag and quality codes) since
   a grossly mislocated point could miswire neighbours.
4. This is a data/validation phase; no spatial estimation runs yet. The W
   object and its domain-id keying are the output, consumed in S2.

Testing: every validation rule has a fixture that triggers it, with assertions
on the specific offending domain; the isolated-domain case is tested
explicitly; W construction is verified on the real 359-commune fixture and its
domain-id alignment asserted. Fresh-process and initial-state coverage per the
standing amendments. All new user-facing strings in EN and FR.

Before starting, restate why W must be keyed to domain_id rather than row
position, and name the validation case whose absence would most likely let a
misaligned or degenerate W through. Then proceed. When done, stop and tell me
what to commit and what PR to open.
```

## Phase S2 — SEBLUP estimator, registry integration, and the OOS/no-MSE contract

```
Read CLAUDE.md and docs/spatial-spike/. Phase S1 (spatial input and W) is
merged. Execute Phase S2 only: register SEBLUP as an estimation method. Branch
seblup-2-estimator from main; confirm HEAD.

PowerShell only; no gh CLI; manual PRs.

This is the correctness core. An incorrect spatial estimate runs cleanly and
returns confident wrong numbers — principle 1 governs this phase.

Deliverables:
1. R/fct_fh_spatial.R implementing SEBLUP via emdi::fh(correlation="spatial",
   corMatrix=W), registered through the existing estimation registry (A5.4) so
   the pipeline dispatches to it without special-casing. Uniform result
   contract with the other methods.
2. Invariant 3 in force: W is aligned to the data by domain_id at fit time, and
   a mis-keyed/permuted W must fail, not silently produce wrong numbers.
3. Invariant 1 in force — the OOS/no-MSE contract. In-sample domains receive
   analytical spatial MSE and hence CV. Out-of-sample domains receive the
   synthetic point estimate ONLY, explicitly marked as carrying no MSE. The
   result object must expose this per-domain distinction so S3/S4 can respect
   it. Do not fabricate an MSE, a CV, or a quality class for an out-of-sample
   spatial domain.
4. Invariant 2 in force — the method space. Detect the spatial+measurement-error
   combination and block it with a clear translated message offering the two
   valid alternatives; never silently drop one. (emdi refuses it anyway; the
   app must refuse it legibly rather than surface emdi's raw error.)
5. Progress feedback per the three-second rule.

Testing: reproduce emdi's OWN documented spatial FH example (the eusilcA_prox
spatial example from emdi's fh docs) to a stated tolerance as the published-
result anchor, and show the test rejects a real defect (a permuted W, or
correlation="no"). A dedicated Invariant-3 alignment test (permuted W fails). A
mandatory spatial-WITH-out-of-sample fixture (Invariant 1) asserting the OOS
domains carry NO MSE and are flagged as point-estimate-only. Test-environment
parity: no library() of emdi or spdep in tests; fully-qualified calls; the
spatial-OOS fixture is the intersection coverage the A11 amendment requires,
now on the spatial axis. Fresh-process and initial-state coverage.

Before starting, restate the difference here between "the spatial estimator ran"
and "the spatial estimator is correct", and name the single test whose failure
most directly indicates a silently-wrong spatial fit (candidates: the permuted-W
alignment test, or the published-example reproduction). Then proceed. Stop when
done and report what to commit and what PR to open.
```

## Phase S3 — Spatial diagnostics and selection

```
Read CLAUDE.md and docs/spatial-spike/. Phase S2 is merged. Execute Phase S3
only: spatial diagnostics and the selection/method-choice surface. Branch
seblup-3-diagnostics-selection from main; confirm HEAD.

PowerShell only; no gh CLI; manual PRs.

Deliverables:
1. A Moran's I test (on the direct estimates and on model residuals), computed
   from W, so a user can JUSTIFY the spatial model rather than assume it. This
   is the diagnostic that answers "is spatial correlation actually present in
   my data" — present it as evidence, with a plain-language interpretation in
   both languages. (The premise that spatial correlation matters for
   agricultural data is exactly what this lets a user verify on their own data.)
2. Extend the selection criterion (Phase 4's family) to the spatial fit. The
   spike (D6) found the spatial fit exposes likelihood AIC/BIC as well as
   residual AdjR2/FH_R2, so the criterion extends more cleanly here than it did
   for ME mode; confirm and wire it, keeping cross-method comparison coherent.
3. The method-choice UI: the app now has a spatial axis alongside the
   census/survey (ME) axis. Present the choice clearly; the spatial+ME cell
   stays blocked (Invariant 2) with its message; selection under the spatial
   model runs within the spatial fit.

Testing: Moran's I computed correctly against an independent recomputation;
selection recovers a planted spatial model on a constructed fixture; the
criterion path is complete and matches an independent recomputation; the
spatial+ME block is asserted in the UI layer. Spatial-with-OOS fixture carried
through (Invariant 1). Fresh-process, initial-state, test-env parity per the
amendments. EN/FR for all new strings.

Before starting, restate what Moran's I is for in this app (why a user needs it)
and confirm the spatial+ME block remains legible. Then proceed. Stop when done.
```

## Phase S4 — Report and dashboard: spatial results and out-of-sample honesty

```
Read CLAUDE.md and docs/spatial-spike/. Phase S3 is merged. Execute Phase S4
only: surface spatial results in the report and dashboard, honestly. Branch
seblup-4-report-dashboard from main; confirm HEAD.

PowerShell only; no gh CLI; manual PRs.

The governing requirement is Invariant 1 made visible. An out-of-sample
spatial domain has a point estimate and NO uncertainty; the report and
dashboard must show it as such and must not present it with the CV, quality
class, or verdict apparatus of an in-sample domain.

Deliverables:
1. Report (A7): spatial model output, the Moran's I result and its
   interpretation, and the spatial diagnostics. In-sample domains carry
   MSE/CV/quality class as usual. Out-of-sample spatial domains are presented
   as point-estimate-only, explicitly labelled "no uncertainty estimate
   available", and excluded from any CV-threshold quality classification. The
   verdict-leads discipline still holds for the in-sample fit.
2. Dashboard (A8): spatial estimates in the table and scatter; the flagged-
   domains panel treats a spatial OOS domain as a distinct flag category
   ("point estimate only, no MSE") with a plain-language reason. The existing
   choropleth (Phase 6) pairs naturally with the spatial model; confirm it
   renders spatial estimates and that OOS domains are visually distinguished.
3. Nowhere in either layer may an out-of-sample spatial domain be shown a CV,
   an RRMSE, or a publishable/not verdict.

Testing: a spatial-with-OOS fixture drives report and dashboard, asserting
SUBSTANTIVELY that OOS domains appear as point-estimate-only with no CV/quality
class and are correctly flagged — assert the ABSENCE of the quality apparatus on
those rows, not merely that the layer renders. Verify the report renders on the
actual WASM build (transitive-dependency rule) since new plots/sections are
added. Fresh-process, initial-state, EN/FR.

Before starting, restate the one thing an out-of-sample spatial domain must
never be shown, and name the test that guards it. Then proceed. Stop when done.
```

## Phase S5 — Spatial example data and bilingual guide

```
Read CLAUDE.md and docs/spatial-spike/. Phase S4 is merged. Execute Phase S5
only: a spatial example dataset and guide updates. Branch seblup-5-data-guide
from main; confirm HEAD.

PowerShell only; no gh CLI; manual PRs.

Deliverables:
1. A bundled spatial example dataset built from the real Burkina Faso communes
   (coordonnees_rgph2019_359.csv), reproducibly generated (seeded), with a
   plausible direct estimate, its variance, and one or two auxiliaries, plus a
   companion version WITH out-of-sample communes (the agricultural scenario:
   some communes surveyed, others predicted). A codebook documenting the
   spatial input and the coordinate-quality caveat.
2. Verify by running each dataset through the actual pipeline that it produces
   what its codebook claims — including that the OOS version genuinely yields
   point-estimate-only domains with no MSE (Invariant 1), demonstrated not
   asserted.
3. Guide and training-material updates (EN and FR, full parity): how to supply
   the spatial input, how to read Moran's I and decide whether the spatial
   model is warranted, and — stated plainly — that SEBLUP gives out-of-sample
   communes a synthetic point estimate with no uncertainty, so for a survey
   dominated by out-of-sample communes the measurement-error (FH-ME) path may
   serve better. Flag any uncertain French statistical term for the A9 review
   rather than guessing.

Testing: each dataset loads and runs to completion; the OOS spatial dataset
demonstrably produces point-estimate-only domains; the guide's described steps
match the running app. This dataset is 359 domains, so it doubles as the
responsiveness fixture for S6.

Before starting, restate why the guide must state the out-of-sample limitation
prominently rather than in passing. Then proceed. Stop when done.
```

## Phase S6 — Packaging, offline re-verification, and release

```
Read CLAUDE.md and docs/spatial-spike/. Phase S5 is merged; the spatial
extension is functionally complete. Execute Phase S6 only: re-package and
release. Branch seblup-6-packaging from main; confirm HEAD.

PowerShell only; no gh CLI; manual PRs.

Deliverables:
1. Re-export the shinylive/WASM build including the spatial code and spdep as a
   declared dependency. Confirm the declared-dependency and transitive-WASM
   checks pass on the actual export (spdep is already bundled, but confirm the
   full spatial path — W construction, SEBLUP fit, Moran's I, report render —
   runs end to end in the exported build).
2. Rendered-responsiveness re-check at 359 domains on the actual WASM build
   (carried discipline from Phase 6/8, now at the larger BF scale): the
   spatial example dataset through the full rendered dashboard. Report a real
   rendered-WASM number, not native, not pure-function.
3. Full offline acceptance test on the actual bundle, network off, exercising
   the spatial path AND the spatial-with-OOS path end to end — upload, W build,
   SEBLUP fit, Moran's I, report export, dashboard — with zero non-loopback
   requests, matching the Phase 8 release-gate standard.
4. Update the offline bundle, USB distribution docs, FAO handover note, bundle-
   size and load-time figures, VERSION and CHANGELOG for the spatial release.

Testing: the offline acceptance run is the release gate; it must cover the
spatial-with-OOS scenario, not only the simple spatial case. Confirm the
existing full suite stays green.

Before starting, restate why the offline acceptance test must exercise the
spatial-with-OOS path specifically. Then proceed. Stop when done. This is the
final spatial phase; treat the offline acceptance test as the release gate.
```

## Out of scope, recorded so it is not relitigated

SEBLUP + measurement error is deferred as undeployable (Invariant 2): `emdi`
refuses the combination by design, and no published reference exists to validate
a custom frequentist combined estimator against, so it cannot meet principle 1.
It is documented as a known limitation, not a roadmap item. If a validated
combined estimator is published in future, that is a fresh spike, not a
resumption of this build.
