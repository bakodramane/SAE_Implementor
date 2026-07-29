# `example_problematic_no_signal.csv` — codebook

**EN** | [FR ci-dessous / FR below](#fr)

## What this dataset demonstrates

The **deliberately problematic case**: 40 districts, one auxiliary
(`extension_staff`) that is, by construction, statistically unrelated to
the target variable. Run through the actual application, it converges (no
estimation error) and passes column validation cleanly (no validation
errors) — the point of this dataset is to fail at the **diagnostics** stage,
not the intake stage, and a trainee should be able to see that distinction.
The efficiency diagnostic fails (median CV reduction ≈ 1%, far below the
5% threshold), so the report/dashboard verdict **leads with the failure**,
exactly as CLAUDE.md section A7's "Non-negotiable" rule requires. This claim
is checked automatically, on every run of the test suite, in
`tests/testthat/test-example-datasets.R` — it is not merely asserted here.

**A genuinely instructive detail, not a contradiction**: the *bias*
diagnostic still passes on this dataset. That is not a mistake in how the
dataset was built — it is the exact phenomenon documented in
`docs/METHODS.md`: when an auxiliary carries no real signal, the model's
random-effect variance dominates, shrinkage is heavy, and the model
estimate (EBLUP) sits close to the direct estimate almost regardless of
which auxiliaries are in the model. The bias check alone would miss that
this model is not actually useful — which is exactly why the verdict looks
at **both** the bias diagnostic and the efficiency diagnostic, and why a
model can still be reported as untrustworthy even when the bias check, on
its own, shows nothing wrong. Point trainees at this specific dataset when
teaching why a single diagnostic is not enough.

## Scenario

Average district-level farm-gate maize price, which in this synthetic
dataset genuinely varies between districts for reasons the auxiliary does
not capture, paired with the number of registered agricultural extension
staff per district — a plausible-sounding but, here, irrelevant auxiliary.
This is a deliberately realistic mistake: a trainee choosing an auxiliary
because it is available and administratively convenient, not because there
is reason to expect a relationship with the target variable.

## Columns

| Column | Role | Type | Units | Description |
|---|---|---|---|---|
| `domain_id` | Domain identifier | Text | — | District name. Unique per row. |
| `direct_est` | Direct estimate | Numeric | local currency units/kg | Survey-based direct estimate of average farm-gate maize price. Present for every district. |
| `direct_var` | Sampling variance | Numeric | (local currency units/kg)² | Sampling variance of `direct_est`. Use the "variance" option, not "standard error", when mapping this column. |
| `n_domain` | Achieved sample size | Integer | market observations | Number of sampled price observations in the district. |
| `extension_staff` | Auxiliary (census/register) | Integer | staff (count) | Number of registered agricultural extension staff posted in the district. Genuinely known exactly (an administrative headcount) — the point of this dataset is not that the auxiliary is measured with error, but that it has no real relationship to the target variable at all. |

## How to use it in the app

1. Upload the file as-is.
2. Map: `domain_id` → Domain identifier, `direct_est` → Direct estimate,
   `direct_var` → Sampling variance (as **variance**), `n_domain` →
   Achieved sample size, `extension_staff` → Auxiliary.
3. On the Method screen, choose **"A complete census or administrative
   register (values known exactly)"** (an administrative headcount is a
   register value, known exactly — the dataset's failure is about
   relevance, not measurement error).
4. Run estimation, then open the diagnostics/report and dashboard. Point
   trainees to the verdict panel first — it should lead with the efficiency
   failure — before looking at any other number.

---

<a id="fr"></a>
## Ce que ce jeu de données démontre (FR)

Le **cas délibérément problématique** : 40 districts, une variable auxiliaire
(`extension_staff`) qui, par construction, n'a statistiquement aucun lien
avec la variable cible. Exécuté dans l'application réelle, il converge
(aucune erreur d'estimation) et passe proprement la validation des colonnes
(aucune erreur de validation) — l'objectif de ce jeu de données est
d'échouer au stade des **diagnostics**, pas au stade de la saisie, et un
stagiaire doit pouvoir observer cette distinction. Le diagnostic
d'efficacité échoue (réduction médiane du CV ≈ 1 %, très en dessous du
seuil de 5 %), de sorte que le verdict du rapport/tableau de bord **place
cet échec en tête**, exactement comme l'exige la règle « non négociable »
de la section A7 de `CLAUDE.md`. Cette affirmation est vérifiée
automatiquement, à chaque exécution de la suite de tests, dans
`tests/testthat/test-example-datasets.R` — elle n'est pas seulement
affirmée ici.

**Un détail réellement instructif, pas une contradiction** : le diagnostic
de *biais*, lui, réussit toujours sur ce jeu de données. Ce n'est pas une
erreur de construction — c'est exactement le phénomène documenté dans
`docs/METHODS.md` : lorsqu'une variable auxiliaire ne porte aucun signal
réel, la variance de l'effet aléatoire domine, le rétrécissement est fort,
et l'estimation du modèle (EBLUP) reste proche de l'estimation directe
presque indépendamment des variables auxiliaires incluses dans le modèle.
Le contrôle de biais seul ne permettrait pas de détecter que ce modèle
n'est en réalité pas utile — c'est exactement pourquoi le verdict examine
**à la fois** le diagnostic de biais et le diagnostic d'efficacité, et
pourquoi un modèle peut être signalé comme non fiable même lorsque le
contrôle de biais, à lui seul, ne révèle rien d'anormal. Utilisez
précisément ce jeu de données pour enseigner pourquoi un seul diagnostic ne
suffit pas.

## Scénario

Prix moyen du maïs au départ de l'exploitation au niveau du district, qui,
dans ce jeu de données synthétique, varie réellement d'un district à
l'autre pour des raisons que la variable auxiliaire ne capture pas, associé
au nombre d'agents de vulgarisation agricole enregistrés par district — une
variable auxiliaire d'apparence plausible mais, ici, sans pertinence. Il
s'agit d'une erreur délibérément réaliste : un stagiaire choisissant une
variable auxiliaire parce qu'elle est disponible et pratique sur le plan
administratif, et non parce qu'il y a une raison d'en attendre un lien avec
la variable cible.

## Colonnes

| Colonne | Rôle | Type | Unité | Description |
|---|---|---|---|---|
| `domain_id` | Identifiant de domaine | Texte | — | Nom du district. Unique par ligne. |
| `direct_est` | Estimation directe | Numérique | unités monétaires locales/kg | Estimation directe, issue de l'enquête, du prix moyen du maïs au départ de l'exploitation. Présente pour chaque district. |
| `direct_var` | Variance d'échantillonnage | Numérique | (unités monétaires locales/kg)² | Variance d'échantillonnage de `direct_est`. Utilisez l'option « variance », et non « erreur type », lors de la correspondance de cette colonne. |
| `n_domain` | Taille d'échantillon réalisée | Entier | observations de marché | Nombre d'observations de prix échantillonnées dans le district. |
| `extension_staff` | Variable auxiliaire (recensement/registre) | Entier | agents (effectif) | Nombre d'agents de vulgarisation agricole enregistrés en poste dans le district. Réellement connu avec exactitude (un effectif administratif) — l'objectif de ce jeu de données n'est pas que la variable auxiliaire soit mesurée avec erreur, mais qu'elle n'ait aucun lien réel avec la variable cible. |

## Utilisation dans l'application

1. Téléversez le fichier tel quel.
2. Correspondance : `domain_id` → Identifiant de domaine, `direct_est` →
   Estimation directe, `direct_var` → Variance d'échantillonnage (en tant
   que **variance**), `n_domain` → Taille d'échantillon réalisée,
   `extension_staff` → Variable auxiliaire.
3. Sur l'écran Méthode, choisissez **« Un recensement complet ou un
   registre administratif (valeurs connues exactement) »** (un effectif
   administratif est une valeur de registre, connue exactement — l'échec
   de ce jeu de données porte sur la pertinence, pas sur l'erreur de
   mesure).
4. Exécutez l'estimation, puis ouvrez les diagnostics/le rapport et le
   tableau de bord. Faites d'abord regarder aux stagiaires le panneau de
   verdict — il doit placer l'échec d'efficacité en tête — avant
   d'examiner tout autre chiffre.
