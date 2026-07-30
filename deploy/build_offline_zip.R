#!/usr/bin/env Rscript
# Assembles the offline training zip from an already-exported static build
# (see deploy/export_shinylive.R) plus the local static-server launcher
# (deploy/offline_launcher/), in the folder layout run_server.R expects:
# site/ next to offline_launcher/. See docs/phase-8/USB-DISTRIBUTION.md for
# how this fits into the wider training-media preparation workflow.
#
# Usage (from the repository root, after deploy/export_shinylive.R has been
# run):
#   Rscript deploy/build_offline_zip.R [site_dir] [output_dir]
#
# site_dir defaults to "deploy/_site" (export_shinylive.R's default output).
# output_dir defaults to "deploy/_dist" and, like deploy/_site, is not
# committed (see deploy/.gitignore).

args <- commandArgs(trailingOnly = TRUE)
site_dir <- if (length(args) >= 1) args[[1]] else "deploy/_site"
output_dir <- if (length(args) >= 2) args[[2]] else "deploy/_dist"

if (!dir.exists(site_dir)) {
  stop(
    "'", site_dir, "' does not exist. Run deploy/export_shinylive.R first.",
    call. = FALSE
  )
}

version <- trimws(readLines("VERSION", n = 1))
zip_name <- sprintf("SAE_Implementor-offline-v%s.zip", version)

stage_dir <- file.path(tempdir(), paste0("SAE_Implementor-offline-stage-", version))
unlink(stage_dir, recursive = TRUE)
app_stage <- file.path(stage_dir, "SAE_Implementor")
dir.create(file.path(app_stage, "site"), recursive = TRUE)

message(sprintf("Staging offline bundle v%s ...", version))
file.copy(list.files(site_dir, full.names = TRUE), file.path(app_stage, "site"), recursive = TRUE)
dir.create(file.path(app_stage, "offline_launcher"), recursive = TRUE)
launcher_files <- list.files("deploy/offline_launcher", full.names = TRUE)
file.copy(launcher_files, file.path(app_stage, "offline_launcher"), recursive = TRUE)

if (!dir.exists(output_dir)) dir.create(output_dir, recursive = TRUE)
zip_path <- normalizePath(file.path(output_dir, zip_name), mustWork = FALSE)
if (file.exists(zip_path)) file.remove(zip_path)

# zip() with a relative destfile is sensitive to the working directory at
# call time, so resolve zip_path to an absolute path first (above), then
# zip from inside the staging directory so the archive's internal paths are
# rooted at "SAE_Implementor/" rather than the full temp-dir path.
old_wd <- setwd(stage_dir)
on.exit(setwd(old_wd), add = TRUE)
utils::zip(zip_path, files = "SAE_Implementor", flags = "-rq")
setwd(old_wd)

if (!file.exists(zip_path)) {
  stop("zip() did not produce '", zip_path, "'. Is a 'zip' executable on PATH?", call. = FALSE)
}
size_mb <- file.info(zip_path)$size / 1024^2
message(sprintf("Wrote %s (%.1f MB)", zip_path, size_mb))
unlink(stage_dir, recursive = TRUE)
