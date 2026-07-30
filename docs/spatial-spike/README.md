# Spatial-extension feasibility spike

**Status: complete, awaiting maintainer sign-off. No application code written**
— this folder is a Phase-0-style feasibility spike (CLAUDE.md A2 discipline)
for a possible spatial extension of the model. Nothing here belongs in the
`R/` tree.

## The question

Can the application add **spatial Fay-Herriot (SEBLUP)** as a method, and —
the decisive sub-question — can SEBLUP be **combined with the Ybarra-Lohr
measurement-error** model? Settled with measured evidence, native **and** under
the actual WASM build, on 359 real Burkina Faso communes.

## Answer in one line

**SEBLUP is feasible under WASM (fast, bit-faithful) but has a first-order
out-of-sample limitation; SEBLUP+ME is refused by `emdi` by explicit design and
cannot be shipped to this project's validation standard.** See
[RECOMMENDATION.md](RECOMMENDATION.md).

## Contents

| File | What it is |
|---|---|
| [RECOMMENDATION.md](RECOMMENDATION.md) | The recommendation: SEBLUP feasibility, the SEBLUP+ME verdict, the data-contract extension, and dependency impact. **Start here.** |
| [NATIVE-BASELINE.md](NATIVE-BASELINE.md) | All six technical findings in native R (the reference values). |
| [WASM-RESULTS.md](WASM-RESULTS.md) | The same tests run under the exported shinylive/WebAssembly build, with the native-identity check. |
| [app/app.R](app/app.R) | The spike Shiny app (button-driven; exported and driven in a browser). |
| [app/coords_359.csv](app/coords_359.csv) | Trimmed commune coordinates bundled into the spike app. |
| [scripts/spike_native.R](scripts/spike_native.R) | Native run for D1, D2, D3, D5, D6. |
| [scripts/spike_native_d4.R](scripts/spike_native_d4.R) | Native run for D4 (out-of-sample) and ME-jackknife timing. |
| `data/` | The supplied source data (359 communes with coordinates; region/province/commune lookup). |

## The six technical findings, in brief

1. **W construction** from coordinates via `spdep` (knn, row-standardised) works under WASM (0.58 s).
2. **SEBLUP** fits under WASM in ~3 s, coefficients identical to native, spatial ρ recovered.
3. **SEBLUP+ME is refused** by `emdi` with an explicit guard (not a silent drop) — identically native and under WASM. **Decisive.**
4. **Out-of-sample under the spatial model**: point estimates yes, but they are purely synthetic (`Xβ`, no spatial borrowing) and carry **no MSE** — neither analytically nor via the (expensive) bootstrap. This is the key design constraint.
5. **Moran's I** (the diagnostic that justifies the spatial model) computes under WASM.
6. **Selection criteria**: the spatial fit exposes likelihood `AIC`/`BIC` plus the residual `AdjR2`/`FH_R2`, so Phase 4's residual-criterion family extends cleanly to the spatial axis.

## Reproduce

Windows PowerShell; adjust the Rscript path. R 4.5.x with `emdi`, `spdep`,
`shinylive`, `httpuv`.

```powershell
$R = "C:\Program Files\R\R-4.5.0\bin\Rscript.exe"
# native baseline:
& $R docs/spatial-spike/scripts/spike_native.R
& $R docs/spatial-spike/scripts/spike_native_d4.R
# WASM: export the spike app, then serve and click D1..D4b in a browser:
& $R -e "shinylive::export('docs/spatial-spike/app', '_spatial_site')"
& $R -e "httpuv::runStaticServer('_spatial_site', port = 7788)"
```
