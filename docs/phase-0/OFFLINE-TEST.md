# Phase 0 — Offline operation test

**Requirement (CLAUDE.md A3, Phase 0 deliverable 5):** serve the exported
folder over a local static server, load it, then disable networking and confirm
the app still runs.

## Method

The offline deployment model (A3) is: the static build shipped as a zip with a
**local static-server launcher**. "Offline" therefore means *no internet, but
the loopback static server running* — loopback (`127.0.0.1`) does not depend on
any network adapter and works with all adapters disabled. Rather than disable
the machine's adapter (which would also sever the development harness), the test
was done in three layers, each stronger than the last:

### Layer 1 — Deployment-model check: everything served from loopback

Served the export with `httpuv::runStaticServer(site, port = 7654)` and loaded
`http://127.0.0.1:7654/` in the browser. The app booted and fitted both models.

### Layer 2 — Network capture: zero external requests

Captured the full network log across a complete load-and-compute cycle
(~90 requests: shinylive JS/CSS, the webR worker, the app HTML, jQuery /
Bootstrap / Shiny assets, `app.json`, and the webR package payloads).
**Every single request targeted `http://127.0.0.1:7654`.** No request to any
CDN, to `repo.r-wasm.org`, or to any other host. The app has no live-internet
dependency at run time by construction.

### Layer 3 — Server killed: served entirely from the service-worker cache

The strongest test. After the shinylive service worker
(`http://127.0.0.1:7654/shinylive-sw.js`, cache `v10::shinyliveServiceworker`,
state `activated`) had cached the runtime:

1. **Stopped the static server** — killed the `Rscript`/`httpuv` process
   holding port 7654. Confirmed down: `Invoke-WebRequest http://127.0.0.1:7654/`
   → *"No connection could be made because the target machine actively refused
   it."*
2. **Reloaded the app** in the browser (cache-busted iframe `src`) with the
   server dead.
3. **Result:** the app booted from scratch and re-fitted **both** models under
   WebAssembly — standard FH and FH-ME coefficients rendered in full, identical
   to the online run — in ~30 s, served **entirely by the service-worker
   cache** with no server and no network in the path.

## Result

**PASS — offline operation confirmed.** The application runs with no internet
and, in the strongest test, with no server at all. This exceeds the deployment
model, which guarantees the loopback launcher is present.

### Caveat for the field bundle

Layer 3 relied on the service worker having previously cached the assets during
an online (or local-server) session. The shipped **offline zip must therefore
include the launcher** (A3, A8-Phase-8) so that first load on an air-gapped
machine is served by the local server — the service-worker warm-cache path is a
bonus for subsequent loads, not the primary offline mechanism. This is already
the intended design; the test confirms it is sound. A full air-gapped
first-load acceptance test on a machine that has *never* seen the app online is
deferred to Phase 8 (its acceptance criteria already require it).
