# Bundled example datasets

**EN** | [FR ci-dessous / FR below](#fr)

Three datasets, generated reproducibly by `generate_examples.R` (seeded, so
re-running it produces the same files) and verified empirically against the
real estimation/diagnostics pipeline in
`tests/testthat/test-example-datasets.R` — every claim below is checked by
that test on every run, not merely asserted here.

| File | Mode | Teaches | Codebook |
|---|---|---|---|
| `example_census_cereal_yield.csv` | Standard FH (census auxiliary) | The clean, single-mode baseline case. Passes both diagnostics. | `example_census_cereal_yield_codebook.md` |
| `example_survey_livestock_me.csv` | FH-ME (survey auxiliary + variance) | Measurement error and out-of-sample domains together. Passes both diagnostics; 12/50 districts are out-of-sample with synthetic predictions. | `example_survey_livestock_me_codebook.md` |
| `example_problematic_no_signal.csv` | Standard FH (census auxiliary) | The verdict-leads-with-failure behaviour: the auxiliary carries no real signal, so the efficiency diagnostic fails and the report/dashboard opens with that finding. Validates cleanly — it fails diagnostics, not intake. | `example_problematic_no_signal_codebook.md` |

To regenerate:

```
Rscript inst/extdata/generate_examples.R
```

See `docs/USER-GUIDE-EN.md` / `docs/USER-GUIDE-FR.md` for how to run these
through the application, and `docs/TRAINING-EXERCISES-EN.md` /
`docs/TRAINING-EXERCISES-FR.md` for a course exercise sheet built around the
contrasts between the three.

---

<a id="fr"></a>
# Jeux de données d'exemple fournis (FR)

Trois jeux de données, générés de manière reproductible par
`generate_examples.R` (avec graine fixe, donc sa réexécution produit les
mêmes fichiers) et vérifiés empiriquement par rapport au pipeline réel
d'estimation/diagnostics dans `tests/testthat/test-example-datasets.R` —
chaque affirmation ci-dessous est vérifiée par ce test à chaque exécution,
pas seulement affirmée ici.

| Fichier | Mode | Enseigne | Codebook |
|---|---|---|---|
| `example_census_cereal_yield.csv` | FH standard (variable auxiliaire de recensement) | Le cas de référence propre, à mode unique. Réussit les deux diagnostics. | `example_census_cereal_yield_codebook.md` |
| `example_survey_livestock_me.csv` | FH-ME (variable auxiliaire d'enquête + variance) | L'erreur de mesure et les domaines hors échantillon ensemble. Réussit les deux diagnostics ; 12 districts sur 50 sont hors échantillon avec des prédictions synthétiques. | `example_survey_livestock_me_codebook.md` |
| `example_problematic_no_signal.csv` | FH standard (variable auxiliaire de recensement) | Le comportement « le verdict place l'échec en tête » : la variable auxiliaire ne porte aucun signal réel, le diagnostic d'efficacité échoue donc, et le rapport/tableau de bord s'ouvre sur ce constat. Passe la validation proprement — il échoue aux diagnostics, pas à la saisie. | `example_problematic_no_signal_codebook.md` |

Pour régénérer :

```
Rscript inst/extdata/generate_examples.R
```

Voir `docs/USER-GUIDE-EN.md` / `docs/USER-GUIDE-FR.md` pour savoir comment
les exécuter dans l'application, et `docs/TRAINING-EXERCISES-EN.md` /
`docs/TRAINING-EXERCISES-FR.md` pour une feuille d'exercices de formation
construite autour des contrastes entre les trois.
