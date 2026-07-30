# Physical-media (USB) distribution -- Phase 8

**Audience: the training coordinator preparing media before a course, not
the trainee.** For the trainee-facing instructions, see
`deploy/offline_launcher/README.md` (bilingual), which ships inside the zip
itself.

This is the **default** distribution channel for training deployments per
CLAUDE.md's amended Phase 8 scope: the exported bundle is large (see
`docs/phase-8/PERFORMANCE.md`) and a 153 MB-class download is itself a
burden in the low-connectivity settings this project targets. The FAO
website download (`docs/phase-8/HANDOVER-FAO-WEB.md`) is the
connectivity-permitting alternative, not the primary path.

## 1. Build the offline zip once, ahead of the course

On one machine with R, `shinylive`, and an internet connection (needed only
for this build step):

```powershell
$RSCRIPT = "C:\Program Files\R\R-4.5.0\bin\Rscript.exe"

# 1. Export the static build (downloads/updates the Wasm package cache on
#    first run; see docs/phase-8/PERFORMANCE.md for timings).
& $RSCRIPT "deploy\export_shinylive.R" "deploy\_site"

# 2. Assemble the offline zip in the layout the launcher expects
#    (site/ + offline_launcher/), and confirm it locally before copying to
#    any USB drive.
& $RSCRIPT "deploy\build_offline_zip.R"
```

This produces `deploy\_dist\SAE_Implementor-offline-vX.Y.Z.zip` containing:

```
SAE_Implementor/
  site/                        (the exported static application)
  offline_launcher/
    Start-SAE-Implementor.bat
    run_server.R
    README.md                  (bilingual trainee instructions)
```

**Verify before duplicating.** Unzip to a fresh folder, double-click
`Start-SAE-Implementor.bat`, and confirm the application loads and both a
standard-FH and an FH-ME-with-out-of-sample run complete -- ideally with
networking disabled (see Gate 1 method in
`docs/phase-8/OFFLINE-ACCEPTANCE.md`). Do this once per release, not once
per USB drive.

## 2. Duplicate to multiple USB drives

A training coordinator preparing, say, 20 drives for a course does not need
anything beyond a file copy -- there is no installer and no per-machine
configuration:

**Windows (PowerShell), one drive at a time:**

```powershell
$Zip = "deploy\_dist\SAE_Implementor-offline-v1.0.0.zip"
$DriveLetter = "E:"   # change per drive
Expand-Archive -Path $Zip -DestinationPath "$DriveLetter\" -Force
```

**Windows (PowerShell), looping over every removable drive currently
attached** -- convenient when duplicating to several drives plugged into a
USB hub at once:

```powershell
$Zip = "deploy\_dist\SAE_Implementor-offline-v1.0.0.zip"
Get-Volume | Where-Object { $_.DriveType -eq 'Removable' -and $_.DriveLetter } |
  ForEach-Object {
    $dest = "$($_.DriveLetter):\"
    Write-Host "Copying to $dest ..."
    Expand-Archive -Path $Zip -DestinationPath $dest -Force
  }
```

No re-export, no per-drive build step, and no internet needed for this
step -- every drive gets a byte-identical copy of the already-verified zip.

## 3. What the trainee does

Covered fully, bilingually, in `deploy/offline_launcher/README.md`, which
travels inside every copy: plug in the drive (or copy the folder to the
laptop), double-click the launcher, wait for the browser to open. No
installation, no admin rights beyond what running a `.bat` file and a local
loopback server require.

## 4. Prerequisite: R (or Python) already present on trainee machines

The launcher (`deploy/offline_launcher/Start-SAE-Implementor.bat`) needs
either R with the `httpuv` package, or Python 3, already installed on the
trainee's machine -- it only serves static files on `127.0.0.1`; the
application itself runs entirely inside the browser via WebAssembly and
needs no R runtime on the client. National statistical offices running SAE
training in R-based courses will typically already have R installed on
training-room machines; confirm this (or pre-install Python 3, or
pre-install R + `install.packages('httpuv')`) as part of room setup, before
the course, not on the day.

## 5. Storage note

At ~90-150 MB (see `docs/phase-8/PERFORMANCE.md`), a single zip fits
comfortably on any USB drive of 1 GB or larger; a standard 8 GB or 16 GB
training-course drive can also carry the Phase 7 example datasets, the
bilingual user guide, and the training-exercise sheet (`docs/`) alongside
it with room to spare.
