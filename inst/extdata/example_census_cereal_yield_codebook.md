# `example_census_cereal_yield.csv` — codebook

**EN** | [FR ci-dessous / FR below](#fr)

## What this dataset demonstrates

A **clean, standard Fay–Herriot case**: 45 districts, every one in-sample, one
auxiliary that comes from a complete agricultural census (so it is treated as
known without error). This is the simplest of the three bundled examples —
use it first. Run through the actual application, it converges, **passes**
both the bias diagnostic and the efficiency diagnostic (median CV reduction
≈ 24%), and the dashboard/report verdict does **not** lead with a failure.
This claim is checked automatically, on every run of the test suite, in
`tests/testthat/test-example-datasets.R` — it is not merely asserted here.

## Scenario

Average cereal yield (kg/ha) estimated from a district-level agricultural
household survey, with cultivated cereal area (thousand hectares) from the
national agricultural census as the auxiliary predictor.

## Columns

| Column | Role | Type | Units | Description |
|---|---|---|---|---|
| `domain_id` | Domain identifier | Text | — | District name. Unique per row. |
| `direct_est` | Direct estimate | Numeric | kg/ha | Survey-based direct estimate of average cereal yield for the district. Present for every district (no out-of-sample domains in this dataset). |
| `direct_var` | Sampling variance | Numeric | (kg/ha)² | Sampling variance of `direct_est`, as produced by the survey's design-based variance estimation. Use the "variance" option, not "standard error", when mapping this column in the app. |
| `n_domain` | Achieved sample size | Integer | households | Number of sampled households in the district. Optional but recommended — drives the shrinkage diagnostic. |
| `cultivated_area_1000ha` | Auxiliary (census/register) | Numeric | thousand hectares | Total area under cereal cultivation in the district, from the agricultural census. Known exactly — this is why the dataset should be run in **census/register mode** (auxiliaries measured without error), not survey mode. |

## How to use it in the app

1. Upload the file as-is.
2. Map: `domain_id` → Domain identifier, `direct_est` → Direct estimate,
   `direct_var` → Sampling variance (as **variance**, not standard error),
   `n_domain` → Achieved sample size, `cultivated_area_1000ha` → Auxiliary.
3. On the Method screen, choose **"A complete census or administrative
   register (values known exactly)"**.
4. Run auxiliary selection (optional — there is only one candidate
   auxiliary) and estimation, then view the diagnostics/report and
   dashboard.

---

<a id="fr"></a>
## Ce que ce jeu de données démontre (FR)

Un cas **propre, en Fay–Herriot standard** : 45 districts, tous dans
l'échantillon, une seule variable auxiliaire provenant d'un recensement
agricole complet (donc traitée comme connue sans erreur). C'est le plus
simple des trois exemples fournis — à utiliser en premier. Exécuté dans
l'application réelle, il converge, **réussit** le diagnostic de biais et le
diagnostic d'efficacité (réduction médiane du CV ≈ 24 %), et le verdict du
tableau de bord/rapport ne place **pas** un constat d'échec en tête. Cette
affirmation est vérifiée automatiquement, à chaque exécution de la suite de
tests, dans `tests/testthat/test-example-datasets.R` — elle n'est pas
seulement affirmée ici.

## Scénario

Rendement céréalier moyen (kg/ha) estimé à partir d'une enquête agricole
auprès des ménages au niveau du district, avec la superficie cultivée en
céréales (milliers d'hectares) issue du recensement agricole national comme
variable auxiliaire.

## Colonnes

| Colonne | Rôle | Type | Unité | Description |
|---|---|---|---|---|
| `domain_id` | Identifiant de domaine | Texte | — | Nom du district. Unique par ligne. |
| `direct_est` | Estimation directe | Numérique | kg/ha | Estimation directe, issue de l'enquête, du rendement céréalier moyen du district. Présente pour chaque district (aucun domaine hors échantillon dans ce jeu de données). |
| `direct_var` | Variance d'échantillonnage | Numérique | (kg/ha)² | Variance d'échantillonnage de `direct_est`, telle que produite par l'estimation de variance basée sur le plan de sondage. Utilisez l'option « variance », et non « erreur type », lors de la correspondance de cette colonne dans l'application. |
| `n_domain` | Taille d'échantillon réalisée | Entier | ménages | Nombre de ménages enquêtés dans le district. Facultatif mais recommandé — alimente le diagnostic de rétrécissement. |
| `cultivated_area_1000ha` | Variable auxiliaire (recensement/registre) | Numérique | milliers d'hectares | Superficie totale cultivée en céréales dans le district, issue du recensement agricole. Connue exactement — c'est pourquoi ce jeu de données doit être exécuté en **mode recensement/registre** (variables auxiliaires mesurées sans erreur), et non en mode enquête. |

## Utilisation dans l'application

1. Téléversez le fichier tel quel.
2. Correspondance : `domain_id` → Identifiant de domaine, `direct_est` →
   Estimation directe, `direct_var` → Variance d'échantillonnage (en tant
   que **variance**, pas erreur type), `n_domain` → Taille d'échantillon
   réalisée, `cultivated_area_1000ha` → Variable auxiliaire.
3. Sur l'écran Méthode, choisissez **« Un recensement complet ou un
   registre administratif (valeurs connues exactement) »**.
4. Exécutez la sélection des variables auxiliaires (facultatif — il n'y a
   qu'une seule variable candidate) puis l'estimation, et consultez ensuite
   les diagnostics/le rapport et le tableau de bord.
