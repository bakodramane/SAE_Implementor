#!/usr/bin/env Rscript
# Reproducible static Shinylive/WebAssembly export of the application (see
# CLAUDE.md Part B, Phase 8). Reuses the export path Phase 0 proved feasible
# (docs/phase-0/README.md) but points it at the real application root
# (app.R, R/, inst/) instead of the Phase 0 spike app.
#
# Usage (from the repository root):
#   Rscript deploy/export_shinylive.R [output_dir]
#
# output_dir defaults to "deploy/_site" and is NOT committed to the repo --
# it is large (~90-150 MB, see docs/phase-8/PERFORMANCE.md) and fully
# reproducible from this script. deploy/.gitignore excludes it.
#
# Requires: shinylive, and every package in tools/ci_dependencies.R
# installed locally (internet needed only the first time, to populate the
# local shinylive/webR package cache).

args <- commandArgs(trailingOnly = TRUE)
output_dir <- if (length(args) >= 1) args[[1]] else "deploy/_site"

app_root <- "."
required_files <- c("app.R", "R", "inst")
missing_files <- required_files[!file.exists(required_files)]
if (length(missing_files) > 0) {
  stop(
    "Run this script from the repository root -- missing: ",
    paste(missing_files, collapse = ", "),
    call. = FALSE
  )
}

if (!requireNamespace("shinylive", quietly = TRUE)) {
  stop("Package 'shinylive' is not installed. Run install.packages('shinylive') first.", call. = FALSE)
}

message(sprintf("Exporting application to '%s' via shinylive::export() ...", output_dir))
t0 <- Sys.time()
shinylive::export(appdir = app_root, destdir = output_dir)
elapsed <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
message(sprintf("Export complete in %.1f s.", elapsed))

size_bytes <- sum(file.info(list.files(output_dir, recursive = TRUE, full.names = TRUE))$size, na.rm = TRUE)
message(sprintf("Exported bundle size: %.1f MB", size_bytes / 1024^2))
message(
  "Next: serve locally to verify, e.g.\n",
  sprintf("  Rscript -e \"httpuv::runStaticServer('%s', port = 7654)\"\n", output_dir),
  "then open http://127.0.0.1:7654/ in a browser. See deploy/offline_launcher/ for the\n",
  "packaged offline launcher used in the distributed bundle."
)
