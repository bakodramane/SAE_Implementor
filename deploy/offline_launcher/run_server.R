#!/usr/bin/env Rscript
# Local static-server launcher for the offline SAE_Implementor bundle (see
# CLAUDE.md section A3 and Part B, Phase 8). WebAssembly assets will not
# load over a plain file:// path, and the shinylive service worker that
# provides cross-origin isolation (see docs/phase-8/HANDOVER-FAO-WEB.md)
# requires a "secure context" -- HTTPS, or loopback (127.0.0.1/localhost),
# which is what this script serves on. This is the mechanism validated in
# the Phase 0 offline test (docs/phase-0/OFFLINE-TEST.md).
#
# Usage: double-click Start-SAE-Implementor.bat (Windows), or run directly:
#   Rscript run_server.R [port]
#
# Requires only the base R installation plus the 'httpuv' package (a single
# small, dependency-light package -- NOT the full application dependency
# chain, since the application itself runs entirely inside the browser via
# WebAssembly; this script's only job is to serve static files on loopback).

args <- commandArgs(trailingOnly = TRUE)
port <- if (length(args) >= 1) as.integer(args[[1]]) else 7654L

# The exported site lives alongside this script, in ../ (i.e. the "site"
# subfolder produced by deploy/export_shinylive.R and shipped one level up
# from deploy/offline_launcher/ in the distributed zip -- see
# docs/phase-8/USB-DISTRIBUTION.md for the exact folder layout).
script_dir <- tryCatch(
  dirname(sys.frame(1)$ofile),
  error = function(e) getwd()
)
site_dir <- normalizePath(file.path(script_dir, "..", "site"), mustWork = FALSE)

if (!dir.exists(site_dir)) {
  stop(
    "Could not find the exported application at '", site_dir, "'.\n",
    "This launcher expects the folder layout produced by the offline zip:\n",
    "  SAE_Implementor/\n",
    "    site/                 (the exported application)\n",
    "    offline_launcher/\n",
    "      run_server.R         (this script)\n",
    "      Start-SAE-Implementor.bat\n",
    call. = FALSE
  )
}

if (!requireNamespace("httpuv", quietly = TRUE)) {
  stop(
    "The 'httpuv' package is required to run the local server.\n",
    "With an internet connection, run: install.packages('httpuv')\n",
    "For a fully offline machine, httpuv must be pre-installed before the\n",
    "training session -- see docs/phase-8/USB-DISTRIBUTION.md.",
    call. = FALSE
  )
}

url <- sprintf("http://127.0.0.1:%d/", port)
message(sprintf("Serving %s at %s", site_dir, url))
message("Leave this window open while using the application. Close it, or press Ctrl+C, to stop the server.")

utils::browseURL(url)
httpuv::runStaticServer(dir = site_dir, port = port)
