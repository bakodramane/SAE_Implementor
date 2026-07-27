# Development notes

Operational gotchas discovered during development that aren't worth a place in
`CLAUDE.md` but would otherwise be rediscovered by a future contributor.

## Dependency version skew before `shinylive::export()`

Before running `shinylive::export()`, ensure locally installed package
versions match those available in the r-wasm binary repository for the target
R version. A version mismatch between a locally installed package and its Wasm
counterpart can surface as an opaque resolver error (e.g. `$ operator is
invalid for atomic vectors`) rather than a clear "version mismatch" message. If
export fails with an unclear error, check package versions before assuming a
package is Wasm-unavailable.

This was hit in Phase 0: the Wasm `ggplot2` (4.0.3) depends on `S7`, but the
locally installed `ggplot2` (3.5.2) did not, so `S7` was absent from the local
library. shinylive's resolver reads each Wasm-closure package's metadata from
the local library and dereferenced the missing `S7` record, producing the
atomic-vector error above. Fixed with `install.packages("S7")`. See
[phase-0/DEPENDENCIES.md](phase-0/DEPENDENCIES.md) for the full account.
