# Spatial-extension spike — native-R baseline

All figures below are from **native R 4.5.0, emdi 2.2.2, spdep 1.3.10**, seed
`2024`, reproducible from `docs/spatial-spike/` via the scripts noted. These
are the reference values the WASM run must reproduce (see
[WASM-RESULTS.md](WASM-RESULTS.md)); the native/WASM identity check is the same
discipline Phase 0 applied to the standard and ME estimators.

> Native emdi/spdep here (2.2.2 / 1.3.10) are one point release behind the
> versions bundled in the WASM build (emdi 2.2.3, spdep 1.4-2, per CLAUDE.md
> A3). The WASM run confirms the coefficients still match to tolerance.

## Data (`data/coordonnees_rgph2019_359.csv`)

- 359 communes, 16 columns; `longitude`/`latitude` present for **all 359** (0 missing), **0 duplicate `code_commune`**.
- Longitude range [-5.35, 2.01], latitude range [9.45, 14.97] — consistent with Burkina Faso.
- **43** communes flagged `controle_requis = True` (lower-quality coordinates), consistent with the "~46 lower-quality points" noted in the brief. Quality codes (`qualite_appariement`): 155 `A_exact_province`, 158 `B_exact_region`, plus 46 across `C/E/F/G/H` (the flagged set). The spike does **not** exclude these — coordinate quality is noted as a data-contract concern for the build phase, not a spike blocker.

## Simulated model (seeded, reproducible)

To exercise SEBLUP meaningfully, the direct estimates carry a genuinely
spatial random effect: `u = (I − 0.6·W)⁻¹ ε` (a SAR process on the knn W),
plus two auxiliaries and per-domain sampling variances:

```
direct_est = 20 + 1.5·x1 − 0.8·x2 + u + e ,  e ~ N(0, direct_var)
```

with auxiliary sampling-variance columns `x1_var`, `x2_var` for the ME arm.

## D1 — W-matrix construction (spdep)

| Function | Result |
|---|---|
| `spdep::knearneigh(xy, k=5, longlat=TRUE)` | OK (great-circle knn) |
| `spdep::knn2nb()` | OK |
| `spdep::nb2mat(style="W", zero.policy=TRUE)` | OK — row-standardised W, **359 × 359**, all row sums ≈ 1 |
| `spdep::nb2listw(style="W")` | OK (needed for Moran's I) |

W built in **0.34 s** natively.

## D2 — SEBLUP (`correlation="spatial"`, `corMatrix=W`)

Fits in **8.61 s** natively; converged.

| | (Intercept) | x1 | x2 |
|---|---|---|---|
| SEBLUP coef | **19.7461** | **1.5006** | **−0.7883** |
| std.error | 0.4125 | 0.0306 | 0.0488 |

- Spatial correlation parameter **ρ = 0.5409215** (true 0.6), spatial variance **1.904824**, convergence `TRUE`.
- These are the reference values embedded in `app/app.R` for the WASM identity check.

## D3 — The combined SEBLUP + ME question (decisive)

- **D3a — ME alone** (`method="me"`, `Ci` array 3×3×359 per A5.2): requires `mse_type="jackknife"` (emdi errors otherwise with a clear message); with that set it fits in **56.07 s** (jackknife loops over all 359 domains). Confirms the ME arm itself works on this data.
- **D3b — the combination** (`method="me"` + `correlation="spatial"` + `Ci` + `corMatrix`): **emdi refuses it with an explicit guard**, verbatim:

  > `For the measurement error model (method = ''me''), it is not possible to incorporate a correlation structure. Correlation must be set to ''no''. See also help(fh).`

  This is the **best possible evidence**: emdi does **not** silently ignore one structure (the dangerous, principle-1-violating case) — it validates the argument combination and rejects it outright. **SEBLUP+ME is unsupported by emdi, by explicit design.**

## D4 — Out-of-sample for the spatial model (headline agricultural case)

40 of 359 communes set out-of-sample (`direct_est`/`direct_var` = NA; auxiliaries kept).

1. **W must be sized to in-sample areas.** With the full 359×359 W and OOS present, emdi errors: *"If out-of-sample areas exist, the columns and rows of corMatrix must have the same lengths like the number of in-sample areas."* Subsetting W to the 319 in-sample communes (and row-restandardising) is required — a real data-contract consequence, distinct from standard/ME mode where `combined_data` simply carries all domains.
2. **OOS point estimates: yes.** With W subset, the spatial fit runs in **2.23 s** and returns EBLUPs for all 40 OOS domains.
3. **But OOS EBLUPs are purely synthetic.** `max |EBLUP_oos − Xβ_oos| = 0` — the OOS predictions are *exactly* the regression synthetic `Xβ`, with **no spatial borrowing** for the out-of-sample areas.
4. **OOS MSE: none, by either route.**
   - Analytical MSE: **0** of 40 OOS domains get a non-NA MSE. emdi warns: *"only for in-sample-domains an analytical MSE for the spatial FH model is implemented. For the out-of-sample domains, no estimate for the MSE is returned."*
   - Parametric bootstrap MSE (`mse_type="spatialparboot"`, B=50): **112.29 s** natively, and **still 0** OOS MSE — emdi warns the same for the bootstrap estimator.

**Consequence for principle 1 / A4:** a spatial model applied to the primary agricultural scenario would hand back OOS point estimates that (a) discard the spatial structure that is the whole reason for choosing the model, and (b) carry **no MSE and therefore no CV** — which A4 and the report/dashboard require for every displayed estimate. This is the single most important design constraint the spike surfaced.

## D5 — Moran's I diagnostic

`spdep::moran.test(..., listw, zero.policy=TRUE)` runs. On this fixture:

| Series | Moran's I | p-value |
|---|---|---|
| Direct estimates | −0.0042 | 0.518 (not significant) |
| Regression residuals | **0.1935** | **1.9 × 10⁻¹⁰** (highly significant) |

A clean teaching result: raw direct estimates show no spatial autocorrelation (they are dominated by the non-spatial auxiliaries), but once the auxiliary signal is regressed out, the spatial structure in the residuals is strong and highly significant — exactly the diagnostic that justifies choosing the spatial model rather than assuming it.

## D6 — Selection criteria emdi exposes for the spatial fit

The spatial fit's `model$model_select` contains **`loglike, AIC, BIC, AdjR2, FH_R2`** (no `KIC`). The standard FH fit exposes `loglike, AIC, BIC, KIC, AdjR2, FH_R2`.

- Unlike the **ME** model (which, per the Phase 4 finding in A6, exposes *no* likelihood-based criteria because Ybarra-Lohr is method-of-moments), the **spatial** model *does* carry a likelihood and therefore real AIC/BIC.
- `AdjR2` and `FH_R2` are present in **all three** modes (standard, spatial, and — via the residual family — ME), so **Phase 4's residual-based criterion family extends cleanly to the spatial axis** with no new machinery; spatial simply *also* offers likelihood AIC/BIC as an optional surfacing, as standard mode already does.

## Reproduce

From the repository root (Windows PowerShell; adjust the Rscript path):

```powershell
$R = "C:\Program Files\R\R-4.5.0\bin\Rscript.exe"
# native baseline (D1, D2, D3, D5, D6):
& $R docs/spatial-spike/scripts/spike_native.R
# D4 out-of-sample + ME-jackknife timing:
& $R docs/spatial-spike/scripts/spike_native_d4.R
```
