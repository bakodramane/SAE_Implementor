# Handover note for the FAO web team

**Audience:** whoever hosts `SAE_Implementor` on an FAO Statistics Division
web property. This document says exactly what to host and what server
configuration, if any, is required. It does not cover the USB/offline
distribution channel (see `docs/phase-8/USB-DISTRIBUTION.md`), which is the
default channel for training deployments and needs no web hosting at all.

## What to host

The output of `deploy/export_shinylive.R` (built by
`.github/workflows/publish-shinylive.yml` on every version tag) is a
**folder of static files** -- HTML, JS, CSS, and WebAssembly binaries.
There is no server-side component: no Shiny Server, no Posit Connect, no
application process, no database, and no build step at request time.

- Host the contents of that exported folder at whatever path you want the
  application to live at (e.g. `https://stats.fao.org/sae-implementor/`).
- Every asset is self-contained; there is no external CDN dependency and no
  live call to any FAO or third-party API at runtime (see
  `docs/phase-0/OFFLINE-TEST.md` for the network-capture evidence this
  claim rests on -- the same property holds for the real application, not
  just the Phase 0 spike).
- Size: roughly 90-150 MB (see `docs/phase-8/PERFORMANCE.md` for the
  measured figure on the current build). Plan storage and bandwidth
  accordingly; a training participant on a slow connection may prefer the
  USB bundle over this download.

## Required server configuration

**One requirement, and it is load-bearing: serve over HTTPS.**

The application ships its own Service Worker
(`shinylive-sw.js`) that provides cross-origin isolation for the WebAssembly
runtime (webR) without requiring you to set `Cross-Origin-Opener-Policy` /
`Cross-Origin-Embedder-Policy` response headers yourself -- the standard
approach ("coi-serviceworker" pattern) that shinylive uses specifically so
static hosts do not need special header support. **Service Workers only
register in a secure context**: HTTPS, or `localhost`/`127.0.0.1` (which is
why the offline launcher, serving on loopback, needs no HTTPS). If this site
is served over plain HTTP on a non-localhost domain, the service worker will
fail to register silently in some browsers or be blocked in others, and the
application will not load correctly. Any standard FAO web hosting already
serving over HTTPS satisfies this with no extra configuration.

**No other special headers are required.** You do not need to set COOP/COEP
headers yourself, and you do not need to set any CORS headers, since all
assets are served from the same origin. Standard static-file MIME type
handling is sufficient (`.wasm` should be served as
`application/wasm`, which virtually every modern static host does by
default; verify this only if you see WebAssembly instantiation errors in
the browser console after deployment).

**No server-side routing is required.** The application is a single-page
app; every request path under the hosted root should resolve to a static
file that already exists in the exported bundle (there is no client-side
router that needs a catch-all rewrite to `index.html`).

## Updating the deployed site

Each version tag (`vX.Y.Z`) pushed to the repository triggers
`.github/workflows/publish-shinylive.yml`, which rebuilds the static export
and publishes it to GitHub Pages as a reference deployment. If FAO hosts the
application on FAO-owned infrastructure rather than GitHub Pages, mirror
that workflow's build steps (`deploy/export_shinylive.R`) and sync the
resulting `deploy/_site/` folder to your hosting target on the same
tag-triggered cadence -- there is no reason for the FAO-hosted copy to lag
behind a tagged release.

## What NOT to do

- Do not attempt to run this as a conventional Shiny Server / Posit Connect
  application. It was deliberately built to need neither (CLAUDE.md section
  A3) -- deploying it that way would work by accident at best and forgo the
  entire point of the WebAssembly approach.
- Do not strip or modify `shinylive-sw.js` or any file under
  `shinylive/webr/` -- these are the WebAssembly runtime and package
  binaries the application needs to run; the export is not meant to be
  hand-edited after the fact.
- Do not enable HTTP caching that would serve a stale `index.html` after a
  new version is published while continuing to serve old service-worker or
  package assets, or vice versa -- prefer your host's standard
  cache-busting/versioned-asset behaviour (Shinylive's exported filenames
  are already content-hashed for the package payloads, so this mostly
  concerns `index.html` and `shinylive-sw.js` themselves; a short max-age or
  `must-revalidate` on those two files is sufficient).
