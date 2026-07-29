# `example_survey_livestock_me.csv` — codebook

**EN** | [FR ci-dessous / FR below](#fr)

## What this dataset demonstrates

The **measurement-error case with out-of-sample domains**: 50 districts, of
which 38 are in-sample (a livestock survey covered them) and 12 are
out-of-sample (the livestock survey did not reach them, but the larger
agricultural survey that supplies the auxiliary did). The auxiliary itself
is an estimate — it carries its own sampling variance — so this dataset must
be run in **survey mode**, fitting `emdi::fh(method = "me")`. Run through
the actual application, it converges, **passes** both the bias diagnostic
and the efficiency diagnostic (median CV reduction ≈ 8%), and produces a
synthetic point prediction for each of the 12 out-of-sample districts (no
direct estimate exists for them). This claim is checked automatically, on
every run of the test suite, in `tests/testthat/test-example-datasets.R` —
it is not merely asserted here.

**Two known limitations, verified empirically and not specific to this
dataset's construction, so a trainer should say them out loud rather than
let a trainee discover them unexplained:**

- **No MSE/CV for out-of-sample domains under measurement error.** Unlike
  the standard Fay–Herriot model, `emdi::fh(method = "me")`'s jackknife MSE
  is `NA` for out-of-sample domains — there is no leave-one-domain-out
  replicate to jackknife over for a domain that was never part of the fit.
  The 12 out-of-sample districts in this dataset get a real synthetic
  point estimate, but no MSE and therefore no CV or quality classification.
  This is an existing estimation-core (Phase 3) property of the ME method
  itself, not a defect in this dataset.
- The model-diagnostics panel's standardised-random-effects check (used in
  the QQ/residual views) is currently unreliable for measurement-error fits
  that include out-of-sample domains, due to a pre-existing computation
  issue in `R/fct_diagnostics.R` unrelated to this dataset — see the
  maintainer's tracked follow-up. The bias diagnostic, efficiency
  diagnostic, and verdict used throughout this codebook and the user guide
  are unaffected.

## Scenario

Average herd size (tropical livestock units per household) estimated from a
district-level livestock survey, with average cropland allocated to fodder
production (hectares) — itself an estimate from a larger, separate
agricultural sample survey — as the auxiliary predictor.

## Columns

| Column | Role | Type | Units | Description |
|---|---|---|---|---|
| `domain_id` | Domain identifier | Text | — | District name. Unique per row. |
| `direct_est` | Direct estimate | Numeric | tropical livestock units/household | Livestock-survey direct estimate of average herd size. **Blank for 12 districts** — those districts are out-of-sample for the livestock survey. |
| `direct_var` | Sampling variance | Numeric | (tropical livestock units/household)² | Sampling variance of `direct_est`. Blank wherever `direct_est` is blank. Use the "variance" option, not "standard error", when mapping this column. |
| `n_domain` | Achieved sample size | Integer | households | Number of sampled households in the district (livestock survey). Present even for out-of-sample rows in this dataset (the livestock survey's sampling frame covered them; the interviews did not complete), but the app only uses it for in-sample shrinkage diagnostics. |
| `fodder_area_ha` | Auxiliary (survey estimate) | Numeric | hectares | Estimated average cropland allocated to fodder production per household, from a larger agricultural sample survey. Present for every district, including the 12 out-of-sample for the livestock survey — this is exactly the standard SAE situation described in CLAUDE.md section A4. |
| `fodder_area_ha_var` | Auxiliary's sampling variance | Numeric | hectares² | Sampling variance of `fodder_area_ha`, from the same agricultural sample survey. This is the column you pair with `fodder_area_ha` in the app's measurement-error pairing interface. |

## How to use it in the app

1. Upload the file as-is.
2. Map: `domain_id` → Domain identifier, `direct_est` → Direct estimate,
   `direct_var` → Sampling variance (as **variance**), `n_domain` →
   Achieved sample size, `fodder_area_ha` → Auxiliary.
3. On the Method screen, choose **"A sample survey or sample-based census
   (values are themselves estimates)"**. This reveals the
   auxiliary-variance pairing interface.
4. Pair `fodder_area_ha` with `fodder_area_ha_var`.
5. Run auxiliary selection and estimation (the app fits the
   measurement-error model), then view the diagnostics/report and
   dashboard. Note the 12 districts flagged as out-of-sample throughout.

---

<a id="fr"></a>
## Ce que ce jeu de données démontre (FR)

Le **cas avec erreur de mesure et domaines hors échantillon** : 50 districts,
dont 38 dans l'échantillon (couverts par une enquête sur le cheptel) et 12
hors échantillon (non couverts par l'enquête sur le cheptel, mais couverts
par l'enquête agricole plus large qui fournit la variable auxiliaire). La
variable auxiliaire est elle-même une estimation — elle comporte sa propre
variance d'échantillonnage — ce jeu de données doit donc être exécuté en
**mode enquête**, en ajustant `emdi::fh(method = "me")`. Exécuté dans
l'application réelle, il converge, **réussit** le diagnostic de biais et le
diagnostic d'efficacité (réduction médiane du CV ≈ 8 %), et produit une
prédiction ponctuelle synthétique pour chacun des 12 districts hors
échantillon (pour lesquels aucune estimation directe n'existe). Cette
affirmation est vérifiée automatiquement, à chaque exécution de la suite de
tests, dans `tests/testthat/test-example-datasets.R` — elle n'est pas
seulement affirmée ici.

**Deux limites connues, vérifiées empiriquement et non spécifiques à la
construction de ce jeu de données, qu'un formateur doit énoncer plutôt que
laisser un stagiaire découvrir sans explication :**

- **Pas de MSE/CV pour les domaines hors échantillon en présence d'erreur
  de mesure.** Contrairement au modèle de Fay–Herriot standard, la MSE
  jackknife de `emdi::fh(method = "me")` vaut `NA` pour les domaines hors
  échantillon — il n'existe pas de réplication par retrait d'un domaine
  (« leave-one-domain-out ») sur laquelle appliquer le jackknife pour un
  domaine qui n'a jamais fait partie de l'ajustement. Les 12 districts hors
  échantillon de ce jeu de données obtiennent une véritable prédiction
  ponctuelle synthétique, mais aucune MSE, et donc aucun CV ni
  classification de qualité. Il s'agit d'une propriété préexistante du
  cœur d'estimation (phase 3) de la méthode ME elle-même, non d'un défaut
  de ce jeu de données.
- Le contrôle des effets aléatoires standardisés du panneau de diagnostics
  du modèle (utilisé dans les vues QQ/résidus) n'est actuellement pas
  fiable pour les modèles avec erreur de mesure comportant des domaines
  hors échantillon, en raison d'un problème de calcul préexistant dans
  `R/fct_diagnostics.R`, sans lien avec ce jeu de données — voir le suivi
  assuré par le mainteneur. Le diagnostic de biais, le diagnostic
  d'efficacité et le verdict utilisés dans ce codebook et le guide de
  l'utilisateur ne sont pas concernés.

## Scénario

Taille moyenne du cheptel (unités de bétail tropical par ménage) estimée à
partir d'une enquête sur le cheptel au niveau du district, avec la
superficie moyenne des terres cultivées consacrées à la production
fourragère (hectares) — elle-même une estimation issue d'une enquête
agricole par sondage plus vaste et distincte — comme variable auxiliaire.

## Colonnes

| Colonne | Rôle | Type | Unité | Description |
|---|---|---|---|---|
| `domain_id` | Identifiant de domaine | Texte | — | Nom du district. Unique par ligne. |
| `direct_est` | Estimation directe | Numérique | unités de bétail tropical/ménage | Estimation directe, issue de l'enquête sur le cheptel, de la taille moyenne du cheptel. **Vide pour 12 districts** — ces districts sont hors échantillon pour l'enquête sur le cheptel. |
| `direct_var` | Variance d'échantillonnage | Numérique | (unités de bétail tropical/ménage)² | Variance d'échantillonnage de `direct_est`. Vide partout où `direct_est` est vide. Utilisez l'option « variance », et non « erreur type », lors de la correspondance de cette colonne. |
| `n_domain` | Taille d'échantillon réalisée | Entier | ménages | Nombre de ménages enquêtés dans le district (enquête sur le cheptel). Présent même pour les lignes hors échantillon dans ce jeu de données (la base de sondage de l'enquête sur le cheptel les couvrait ; les entretiens n'ont pas été menés à terme), mais l'application ne l'utilise que pour les diagnostics de rétrécissement des domaines dans l'échantillon. |
| `fodder_area_ha` | Variable auxiliaire (estimation d'enquête) | Numérique | hectares | Estimation de la superficie moyenne cultivée consacrée à la production fourragère par ménage, issue d'une enquête agricole par sondage plus vaste. Présente pour chaque district, y compris les 12 hors échantillon pour l'enquête sur le cheptel — c'est exactement la situation type d'estimation sur petits domaines décrite à la section A4 de `CLAUDE.md`. |
| `fodder_area_ha_var` | Variance d'échantillonnage de la variable auxiliaire | Numérique | hectares² | Variance d'échantillonnage de `fodder_area_ha`, issue de la même enquête agricole par sondage. C'est la colonne à associer à `fodder_area_ha` dans l'interface d'appariement erreur de mesure de l'application. |

## Utilisation dans l'application

1. Téléversez le fichier tel quel.
2. Correspondance : `domain_id` → Identifiant de domaine, `direct_est` →
   Estimation directe, `direct_var` → Variance d'échantillonnage (en tant
   que **variance**), `n_domain` → Taille d'échantillon réalisée,
   `fodder_area_ha` → Variable auxiliaire.
3. Sur l'écran Méthode, choisissez **« Une enquête par sondage ou un
   recensement par sondage (les valeurs sont elles-mêmes des estimations) »**.
   Cela affiche l'interface d'appariement des variances des variables
   auxiliaires.
4. Associez `fodder_area_ha` à `fodder_area_ha_var`.
5. Exécutez la sélection des variables auxiliaires puis l'estimation
   (l'application ajuste le modèle avec erreur de mesure), puis consultez
   les diagnostics/le rapport et le tableau de bord. Notez les 12 districts
   signalés comme hors échantillon tout au long du parcours.
