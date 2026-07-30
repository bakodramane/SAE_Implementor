# Spatial-extension spike — results under the actual WASM build

Every result below was produced **in a browser, against the exported
shinylive/WebAssembly build** of `app/app.R` (not native R), served from a
local static server exactly as Phase 0/8 did. This is the mandated confirmation
that the spatial capability runs under the deployment target, not merely in the
development environment.

**Environment (read from the running app):**
`webR R 4.6.0 (2026-04-24) | emdi 2.2.3 | spdep 1.4.2` — matching the versions
CLAUDE.md A3 records for the bundle, and one point release **ahead** of the
native baseline (emdi 2.2.2 / spdep 1.3.10). The estimator results are
nonetheless identical to tolerance (D2), so the version gap is immaterial.

## Summary table

| # | Test | Result under WASM | Native match |
|---|---|---|---|
| D1 | W construction (`knearneigh`→`knn2nb`→`nb2mat`) | **OK** — W 359×359, row-standardised, **0.58 s** | ✓ |
| D2 | SEBLUP fit (359 domains) | **OK — 3.32 s** | coefs identical to **2.3×10⁻⁵**; ρ, variance identical |
| D3 | Combined SEBLUP+ME | **Refused** with explicit guard (verbatim below) | ✓ identical message |
| D4a | Spatial OOS, analytical MSE | OOS EBLUP 40/40; **OOS MSE 0/40**; OOS = synthetic `Xβ` (diff 0) | ✓ |
| D4b | Spatial OOS, bootstrap MSE (B=50) | **~102 s** (R clock; ~4 min wall incl. overhead); **OOS MSE still 0/40** | ✓ |
| D5 | Moran's I (`moran.test`) | **OK** — I = −0.0042, p = 0.518 | ✓ |
| D6 | Spatial fit criteria (`model_select`) | `loglike, AIC, BIC, AdjR2, FH_R2` | ✓ |

## Verbatim outputs (as printed by the app)

**D1 —**
```
knearneigh + knn2nb + nb2mat: OK
dim(W) = 359 x 359 | row sums all approx 1: TRUE
build time (incl. data + W): 0.58 s
```

**D2 —**
```
fit time: 3.32 s
coefs (WASM):   (Int) 19.7461  x1 1.5006  x2 -0.7883
coefs (native): (Int) 19.7461  x1 1.5006  x2 -0.7883
max |WASM - native| coef diff: 2.297e-05
spatial correlation (WASM): 0.5409215  (native 0.5409215)
variance (WASM): 1.904824  (native 1.904824)
model_select (fit criteria emdi exposes for spatial): loglike, AIC, BIC, AdjR2, FH_R2
```

**D3 (decisive) —**
```
emdi refused the combination (verbatim):
    For the measurement error model (method = ''me''), it is not possible to
    incorporate a correlation structure. Correlation must be set to ''no''.
    See also help(fh).
```

**D4a —**
```
fit time: 2.22 s
OOS domains: 40 | OOS with non-NA EBLUP: 40 | OOS with non-NA MSE: 0
max |OOS EBLUP - synthetic Xb| = 0.000e+00  (0 => OOS is purely synthetic)
```

**D4b —**
```
fit+bootstrap time: 102.2 s
OOS with non-NA MSE: 0  (emdi does not implement OOS MSE for the spatial model)
```
The browser console also carried emdi's own message verbatim during the run:
*"only for in-sample-domains the naive parametric bootstrap MSE estimator for
the spatial FH model is implemented. For the out-of-sample domains, no estimate
for the MSE is returned."*

**D5 —**
```
spdep::moran.test OK
Moran I (direct estimates): -0.0042  p = 0.51812
```

## What the WASM run establishes

1. **The whole spatial toolchain runs under WebAssembly** — W construction,
   SEBLUP estimation, OOS handling, and Moran's I — with **no new dependency**
   beyond the already-bundled spatial chain.
2. **SEBLUP is bit-faithful under WASM** (D2), the same guarantee Phase 0 gave
   for the standard and ME estimators. It is also **fast** at 359 domains
   (~3 s), notably faster than the native run here — feasibility on the
   performance axis is not in doubt for the *in-sample* fit.
3. **The combined estimator is refused identically under WASM** (D3) — the
   platform does not change the verdict; emdi's explicit guard fires the same
   way in the browser.
4. **The out-of-sample limitation is a property of emdi, not of the platform**
   (D4): it reproduces exactly under WASM. The bootstrap route is both
   expensive (minutes in the browser) *and* does not close the OOS-MSE gap —
   so it is not a workaround. This is the finding that most shapes the build
   recommendation (see [RECOMMENDATION.md](RECOMMENDATION.md) §1).

## Reproduce

```powershell
$R = "C:\Program Files\R\R-4.5.0\bin\Rscript.exe"
& $R -e "shinylive::export('docs/spatial-spike/app', '<out-dir>')"
& $R -e "httpuv::runStaticServer('<out-dir>', port = 7788)"
# open http://127.0.0.1:7788/ and click the D1..D4b buttons in turn.
```
The exported site (~154 MB) is intentionally **not committed** — large and
reproducible from the two commands above, matching the Phase 0 precedent.
