# SAE_Implementor

SAE_Implementor is an open-source application that takes a prepared CSV of
area-level direct estimates and auxiliary variables and produces small area
estimates (SAE) with automatic auxiliary variable selection, a full
diagnostic report, and an interactive quality-check dashboard.

It targets statisticians in national statistical offices and ministries of
agriculture, particularly in settings with limited R programming experience
and unreliable internet connectivity. It is hosted by the FAO Statistics
Division and used as the practical tool in in-country SAE training courses.
The interface, validation messages, dashboard, and exported report are all
available in English and French, switchable at any time.

**Status.** The estimation, validation, selection, diagnostics, and dashboard
functionality described above is being built out phase by phase and is not
yet present. This README describes the project's purpose and how to run what
currently exists: the application shell, navigation skeleton, and
localisation framework. See `CLAUDE.md` for the full phased build plan.

## What it does, methodologically

SAE_Implementor fits Fay–Herriot small area models — the standard
area-level model, and a measurement-error variant for when auxiliary
variables are themselves survey estimates rather than known census values —
selects auxiliary variables automatically with a fully inspectable selection
path, and produces a bilingual diagnostic report and dashboard so a trainee
can see not just the final numbers but how the model got there.

## Running the application

### Online

The application is distributed as a folder of static files (a Shinylive/
WebAssembly build) that runs entirely in the browser — there is no server-side
R process. Once Phase 8 packaging is complete, the FAO Statistics Division
will host this folder directly; visiting the URL is all that is required.

### Offline

Because WebAssembly assets will not load over a plain `file://` path, the
offline distribution ships as a zip containing the static build plus a small
local static-server launcher. Run the launcher, which starts a local server
and opens the application in your browser; once loaded, the application runs
entirely offline with no further network access, which was verified during
the Phase 0 feasibility spike (see `docs/phase-0/OFFLINE-TEST.md`). This is
the primary distribution path for training events with poor connectivity,
typically handed out on a USB drive; downloading the same zip from the FAO
website is the alternative for participants with adequate connectivity.

The full packaging and offline-launcher instructions are a Phase 8
deliverable and are not yet built.

### Running from source (development)

You will need R (4.5 or later) and the following packages:

```r
install.packages(c("shiny", "bslib", "shiny.i18n"))
```

Then, from the repository root:

```r
shiny::runApp(".")
```

This launches the current application shell in your default browser: the
navigation skeleton for every planned view, and a working language toggle in
the top-right of the navbar. Each view currently shows a placeholder stating
which phase will implement it.

## Repository layout

- `app.R` — application entry point.
- `R/` — Shiny modules (`mod_*.R`) and estimation/validation functions
  (`fct_*.R`, `utils_*.R`). See each file's roxygen documentation for what it
  will do and which phase implements it.
- `inst/i18n/translations.json` — the single source of truth for every
  user-facing string, in English and French.
- `tests/` — `testthat` unit tests and `shinytest2` end-to-end browser tests.
- `docs/` — methodological notes, the phase 0 feasibility evidence, and (as
  later phases land) the bilingual user guide.
- `deploy/` — Shinylive export and offline packaging scripts (Phase 8).
- `CLAUDE.md` — the project constitution and full phased build plan.

## Contributing

This project is built phase by phase against a fixed constitution
(`CLAUDE.md`), with each phase reviewed and signed off before the next
begins. If you are picking this up as a contributor rather than continuing
the phased build, read `CLAUDE.md` in full first — in particular section A9
on localisation (no user-facing string may be hard-coded; a CI check enforces
this) and section A11 on testing standards.

## Licence

See `LICENSE`.
