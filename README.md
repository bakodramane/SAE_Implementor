# SAE Implementor

**Bilingual, offline-capable small area estimation for survey statisticians.**

SAE Implementor is an open-source R/Shiny application for producing area-level small area estimates from direct survey estimates and auxiliary variables. It is designed for national statistical offices, ministries of agriculture, researchers and training participants, including users with limited R programming experience or internet connectivity.

**Project status:** version 1.0.0 (30 July 2026), with the initial estimation, validation, diagnostics, bilingual training and offline packaging phases completed according to the [changelog](CHANGELOG.md). Review diagnostics and model assumptions before using results in official publications.

## What the application does

- Imports and validates a prepared CSV with one row per area, direct estimates, sampling variances or standard errors, and auxiliary variables.
- Fits standard Fay–Herriot and measurement-error Fay–Herriot models using `emdi`, with support for auxiliaries estimated from surveys.
- Supports inspectable auxiliary-variable selection and model-quality diagnostics, with an interactive dashboard and diagnostic report.
- Offers an English/French interface, bundled example datasets and practical training exercises.
- Runs locally or as a static Shinylive/WebAssembly application; the offline bundle requires a local launcher, not a remote R server.

This is an area-level tool, not a unit-level microdata estimator. Model-based estimates are not automatically suitable for publication; statistical review remains essential.

## Start here

| Resource | Purpose |
| --- | --- |
| [English user guide](docs/USER-GUIDE-EN.md) | Prepare data, run models and interpret results |
| [Guide d’utilisation en français](docs/USER-GUIDE-FR.md) | Instructions en français |
| [English training exercises](docs/TRAINING-EXERCISES-EN.md) / [Exercices en français](docs/TRAINING-EXERCISES-FR.md) | Hands-on practice |
| [Example datasets](inst/extdata/README.md) | Bundled data and codebooks |
| [Methodological notes](docs/METHODS.md) | Estimation, selection and diagnostic decisions |
| [Offline distribution guide](docs/phase-8/USB-DISTRIBUTION.md) | Prepare a self-contained training bundle |

## Run the application

### Browser or offline bundle

The project includes a [Shinylive publication workflow](.github/workflows/publish-shinylive.yml) and an offline packaging workflow. Check [releases](https://github.com/bakodramane/SAE_Implementor/releases) for available downloads. A live hosting URL is not asserted here. For offline use, follow the [bilingual launcher instructions](deploy/offline_launcher/README.md). Do not open the static HTML with `file://`; WebAssembly requires a local HTTP server or an appropriate HTTPS host.

### From source

Use R 4.5 or later. Consult the [development notes](docs/DEVELOPMENT.md) and [dependency setup script](tools/ci_dependencies.R) for dependencies and WebAssembly compatibility. From the repository root, after installing the dependencies:

```r
shiny::runApp(".")
```

## Repository layout

- `app.R`, `R/`: application entry point, modules and estimation functions.
- `inst/`: bundled datasets and English/French translations.
- `tests/`: unit and browser tests.
- `docs/`: user guides, training material and methodological documentation.
- `deploy/`: static export and offline packaging.
- `CLAUDE.md`: development specification and contributor conventions.

## Contributing and support

Use [GitHub Issues](https://github.com/bakodramane/SAE_Implementor/issues) to report reproducible problems or suggest improvements. Do not upload confidential survey data. Contributors should read [CLAUDE.md](CLAUDE.md) and the [development notes](docs/DEVELOPMENT.md), preserve bilingual strings and include tests for statistical changes.

## Licence and attribution

MIT — see [LICENSE](LICENSE). This repository's availability does not establish institutional endorsement, hosting or validation for a specific statistical use. See the [methodological notes](docs/METHODS.md) for references and the rationale behind model choices.
