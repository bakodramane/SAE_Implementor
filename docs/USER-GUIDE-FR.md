# Guide de l'utilisateur (français)

*[User guide in English: `USER-GUIDE-EN.md`]*

Ce guide accompagne un praticien d'enquête à travers SAE_Implementor de
bout en bout : préparer votre fichier CSV, exécuter l'application et,
surtout, lire et agir sur ce qu'elle vous indique quant à la qualité de
votre modèle. Il ne suppose aucune expérience préalable en programmation
R. Chaque nom d'écran, libellé de bouton et message cité ici est repris
exactement de l'application en cours d'exécution
(`inst/i18n/translations.json`), et non paraphrasé de mémoire — si le
libellé de l'application venait à changer, ce guide serait alors obsolète
et devrait être corrigé pour s'y conformer, et non l'inverse.

**Note de traduction destinée au relecteur francophone** : quelques termes
statistiques ont été traduits avec la meilleure équivalence disponible
mais méritent une relecture par un statisticien francophone avant
diffusion, conformément à `CLAUDE.md` section A9 (« French is a first-class
language, reviewed by a French-speaking statistician before release »).
Ils sont marqués **[à vérifier]** dans le texte ci-dessous : « rétrécissement »
pour *shrinkage*, « estimateur de régression synthétique » pour *synthetic
regression estimator*, et « rapport signal/bruit » pour *signal-to-noise
ratio*. Ces trois choix suivent déjà l'usage retenu dans l'interface même
de l'application (`inst/i18n/translations.json`) et dans `docs/METHODS.md` ;
ils sont signalés ici par prudence, pas parce qu'une erreur est
suspectée.

Trois jeux de données d'exemple accompagnent ce guide — voir
`inst/extdata/README.md` et le codebook situé à côté de chaque fichier
CSV. La feuille d'exercices de formation (`TRAINING-EXERCISES-FR.md`)
fait parcourir les trois à un stagiaire ; ce guide se concentre sur le
fonctionnement de l'application elle-même.

## 1. Ce que fait cette application

SAE_Implementor prend un fichier CSV préparé de estimations directes
d'enquête et de variables auxiliaires **au niveau des domaines** (district,
région, etc.) et produit des **estimations sur petits domaines** — des
estimations fondées sur un modèle qui emprunte de la force à l'information
auxiliaire pour être plus précises que la seule estimation directe de
l'enquête, en particulier pour les domaines à faible échantillon. Elle ne
traite pas les microdonnées au niveau des unités ; vous préparez vous-même
le résumé au niveau des domaines avant de le téléverser.

Deux engagements de conception ont de l'importance pour la lecture de ce
guide :

- **L'application vous signale clairement lorsqu'un modèle ne doit pas
  être considéré comme fiable.** Elle ne produit jamais un résultat
  d'apparence assurée mais silencieusement erroné. La section 6 ci-dessous
  est, pour cette raison, la section la plus importante de ce guide.
- **Elle fonctionne entièrement hors ligne**, une fois chargée, et n'a
  besoin d'aucune connexion internet pour s'exécuter, estimer ou produire
  un rapport.

## 2. Préparer votre fichier CSV

Votre fichier doit comporter une ligne par domaine (district, région, ...),
avec les colonnes suivantes :

| Ce dont vous avez besoin | Remarques |
|---|---|
| Un identifiant de domaine | Texte ou nombre, unique sur chaque ligne. |
| Une estimation directe | Le chiffre produit par votre enquête pour chaque domaine (une moyenne, un total, un taux — quel que soit l'indicateur que vous estimez). Laissez cette valeur **vide** pour un domaine que votre enquête n'a pas couvert mais que vos données auxiliaires couvrent (un domaine « hors échantillon », fréquent dans les enquêtes agricoles — voir ci-dessous). |
| Une variance d'échantillonnage ou une erreur type | Le degré d'incertitude de votre estimation directe. L'application vous demande laquelle des deux vous possédez, et met automatiquement au carré une erreur type. Doit être un nombre positif pour chaque domaine disposant d'une estimation directe. |
| Une ou plusieurs variables auxiliaires | Des colonnes numériques que vous pensez liées à votre indicateur cible (par exemple la superficie cultivée, la population, un indicateur de recensement). Doivent être présentes pour **chaque** domaine, y compris les domaines hors échantillon. |
| (Recommandé) la taille d'échantillon réalisée par domaine | Non obligatoire, mais fortement recommandée — elle alimente le diagnostic de rétrécissement **[à vérifier]** qui montre les petits domaines emprunter davantage au modèle. |

**D'où proviennent vos variables auxiliaires ?** Cela change les colonnes
dont vous avez besoin et le modèle que l'application ajuste :

- Si vos variables auxiliaires proviennent d'un **recensement complet ou
  d'un registre administratif**, leurs valeurs sont connues avec
  exactitude. C'est le modèle standard, le plus simple.
- Si vos variables auxiliaires proviennent d'une **enquête par sondage ou
  d'un recensement par échantillonnage**, elles sont elles-mêmes des
  estimations, avec leur propre erreur d'échantillonnage. Vous avez alors
  besoin, en plus, **pour chacune de ces variables auxiliaires, d'une
  colonne donnant la variance d'échantillonnage propre à cette variable**
  — l'application vous demandera d'associer explicitement chaque variable
  auxiliaire à sa colonne de variance ; elle ne devine jamais cette
  association.

**Domaines hors échantillon.** Si votre enquête directe couvre moins de
domaines que votre recensement (une situation courante — une enquête
agricole par sondage couvre généralement un sous-ensemble des districts
couverts par un recensement agricole), laissez `direct_est` vide pour les
domaines que votre enquête n'a pas atteints, mais conservez leurs valeurs
auxiliaires. L'application les détecte automatiquement, les prédit à
partir du seul modèle, et les signale partout où une estimation est
affichée — car, à la différence d'un domaine dans l'échantillon, il
n'existe aucune estimation directe à laquelle les comparer.

L'application valide votre fichier et vous donne un message précis et
exploitable pour chaque problème détecté — un identifiant de domaine en
double, une variance d'échantillonnage manquante ou non positive, des
valeurs non numériques dans une colonne numérique, des variables
auxiliaires manquantes pour un domaine hors échantillon, des variables
auxiliaires quasi parfaitement corrélées, trop peu de domaines pour un
modèle stable, une variable auxiliaire en mode enquête sans variance
associée, et des valeurs de variance d'échantillonnage invraisemblables.
Si vous rencontrez l'un de ces cas, la colonne décrite est l'endroit à
examiner — l'application ne poursuit pas tant que le problème n'est pas
corrigé.

## 3. Exécuter l'application, étape par étape

La barre de navigation comporte sept onglets, dans l'ordre d'utilisation :

**Téléversement → Correspondance des colonnes → Méthode → Sélection des
auxiliaires → Estimation → Diagnostics et rapport → Tableau de bord**

### Téléversement

Choisissez votre fichier CSV préparé. L'application détecte
automatiquement l'encodage des caractères et le séparateur de colonnes du
fichier, et vous montre un aperçu (nombre de lignes et de colonnes,
encodage détecté, séparateur détecté). Si elle ne peut pas déterminer le
séparateur avec certitude, ou si le fichier est analysé en une seule
colonne, elle vous le signale précisément plutôt que de deviner.

### Correspondance des colonnes

Attribuez à chacune des colonnes de votre CSV un rôle : **Identifiant de
domaine**, **Estimation directe**, **Variance d'échantillonnage ou erreur
type** (avec une bascule demandant *« Cette colonne contient-elle une
variance ou une erreur type ? »*), **Taille de l'échantillon par domaine
(facultatif)**, et **Variables auxiliaires** (vous pouvez en sélectionner
plusieurs). L'application propose une estimation automatique raisonnable
à partir des noms de vos colonnes, que vous pouvez toujours modifier. Les
résultats de validation ne sont pas affichés sur cet écran — ils
apparaissent sur l'écran suivant, **Méthode**, une fois la correspondance
terminée.

### Méthode

Cet écran comporte deux parties. Répondez d'abord à la question : **« D'où
proviennent vos variables auxiliaires ? »**

- *« Un recensement complet ou un registre administratif (valeurs connues
  avec exactitude) »* — mode recensement.
- *« Une enquête par sondage ou un recensement par échantillonnage (les
  valeurs sont elles-mêmes des estimations) »* — ceci affiche une interface
  d'appariement : **« Attribuez la colonne donnant la variance
  d'échantillonnage propre à chaque auxiliaire »**, avec un menu déroulant
  par variable auxiliaire, chacun intitulé *« Colonne de variance
  d'échantillonnage pour "<nom>" »*.

Ensuite, en dessous, les **résultats de validation** de vos colonnes
attribuées : une fois chaque rôle requis attribué, vous verrez soit
**« Validé : *N* domaine(s) dans l'échantillon, *N* domaine(s) hors
échantillon »**, soit un message d'erreur précis vous indiquant exactement
quoi corriger. C'est également ici que vous verrez tout avertissement — par
exemple, trop peu de domaines dans l'échantillon pour un modèle stable —
qui ne vous empêche pas de continuer mais qui doit vous inciter à
interpréter les résultats avec prudence.

### Sélection des auxiliaires

Si vous avez plus d'une variable auxiliaire candidate, cet écran exécute
la sélection automatique pour vous plutôt que de vous laisser deviner
laquelle inclure. Choisissez un **critère de sélection** (l'AIC
conditionnel est la valeur par défaut ; l'AIC, le BIC, le KIC et le R²
ajusté sont également proposés) et une **stratégie de recherche**
(ascendante, descendante, bidirectionnelle, ou exhaustive par meilleur
sous-ensemble pour de petits ensembles de candidats). Vous pouvez mettre
une variable auxiliaire en **inclusion forcée** si vous savez qu'elle doit
rester dans le modèle, ou en **exclusion forcée** si vous savez qu'elle ne
doit jamais être envisagée.

Cliquez sur **« Exécuter la sélection »**. Le résultat affiche le **chemin
de sélection** — chaque modèle candidat examiné, dans l'ordre, avec sa
valeur de critère et la variable ajoutée, retirée ou considérée à chaque
étape, se terminant par le **modèle final**. Ce n'est délibérément pas une
boîte noire : vous pouvez voir exactement pourquoi chaque variable
auxiliaire a été conservée ou retirée. Voir la section 5 ci-dessous pour
savoir comment le lire, en particulier en mode enquête (erreur de mesure).

### Estimation

Cliquez sur **« Exécuter l'estimation »**. Ceci ajuste le modèle choisi
par les écrans précédents (Fay-Herriot standard, ou Fay-Herriot avec
erreur de mesure) et affiche les coefficients estimés, la variance de
l'effet aléatoire, ainsi qu'un tableau complet : domaine, estimation
directe, EQM/CV directe, estimation du modèle, EQM/CV du modèle, et le
signalement hors échantillon. Si la variance entre domaines (effet
aléatoire) s'avère nulle ou quasi nulle, l'application vous indique
clairement que le modèle s'est réduit à un estimateur de régression
synthétique **[à vérifier]** — les estimations directes propres à chaque
domaine ne contribuent presque plus, et vous devez en tenir compte dans
l'interprétation des résultats.

### Diagnostics et rapport

Cet écran affiche d'abord le **verdict** — voir la section 6, qui est le
cœur de ce guide — et vous permet de générer un rapport HTML complet,
autonome et bilingue (avec un fichier de paramètres permettant de
reproduire l'exécution). Pour obtenir un PDF, ouvrez le rapport HTML
téléchargé dans votre propre navigateur et utilisez sa fonction
d'impression, en choisissant « Enregistrer au format PDF » — le rapport
est conçu pour s'imprimer proprement.

### Tableau de bord

Une version explorable et interactive des mêmes éléments de preuve : un
tableau des estimations triable, filtrable et exportable en CSV ; un
nuage de points direct contre modèle ; une comparaison des CV ; une vue de
stabilité du classement (comment le classement des domaines évolue entre
les estimations directes et celles du modèle — important, car les
décideurs classent les zones) ; un graphique de rétrécissement
**[à vérifier]** ; des diagnostics des résidus ; et une carte choroplèthe
facultative si vous téléversez un fichier de limites GeoJSON. **Au-dessus
de tout cela, le panneau des domaines signalés est toujours visible** —
chaque domaine hors échantillon, à CV élevé, fortement influent sur
l'ajustement, ou présentant un écart important entre son estimation
directe et celle du modèle, chacun avec la raison précise de son
signalement. Vous n'avez besoin de trier ni de filtrer quoi que ce soit
pour le voir.

## 4. Choisir le mode recensement ou le mode enquête

Posez-vous une seule question pour chaque variable auxiliaire : **sa
valeur est-elle connue exactement, ou est-elle elle-même une estimation ?**

- Un recensement agricole national, un recensement de la population ou un
  registre administratif vous donnent une valeur connue exactement —
  utilisez le **mode recensement**.
- Une grande enquête auprès des ménages, ou un recensement agricole par
  échantillonnage, vous donnent une valeur qui est elle-même une
  estimation, avec sa propre erreur d'échantillonnage — utilisez le **mode
  enquête**, et fournissez la colonne de variance d'échantillonnage de
  cette variable auxiliaire lorsque cela vous est demandé.

Se tromper dans le sens de traiter une variable auxiliaire issue d'une
enquête comme si elle était exacte tend à **sous-estimer** l'incertitude
réelle de votre modèle final — les notes méthodologiques de l'application
elle-même (`docs/METHODS.md`) expliquent pourquoi ignorer l'erreur de
mesure propre à une variable auxiliaire atténue la relation ajustée et
sous-estime l'EQM du modèle. En cas de doute, si le chiffre provient d'un
échantillon plutôt que d'un dénombrement complet, utilisez le mode
enquête.

## 5. Lire le chemin de sélection

Le tableau du chemin de sélection (écran Sélection des auxiliaires, et le
rapport exporté) liste chaque modèle candidat examiné par la recherche,
dans l'ordre, avec des colonnes pour l'étape, l'action effectuée (Départ,
Ajout, Retrait, Considéré), la variable concernée, les variables
auxiliaires présentes dans le modèle à ce stade, et la valeur du critère —
avec le modèle choisi à chaque étape marqué, et le modèle final marqué
séparément.

**En mode enquête (erreur de mesure), consultez aussi le tableau du
rapport signal/bruit [à vérifier].** Pour chaque variable auxiliaire
candidate, il affiche la variance d'échantillonnage moyenne propre à cette
variable en regard de sa variance entre domaines. Une variance
d'échantillonnage élevée par rapport à la variance entre domaines signifie
que la variable auxiliaire est mesurée de façon trop imprécise pour être
réellement utile, même si elle paraît fortement liée à votre variable
cible sur le papier. C'est pourquoi la sélection est exécutée séparément
dans chaque mode plutôt que de réutiliser une sélection faite en mode
standard : **une variable auxiliaire fortement liée mais mesurée avec
beaucoup d'erreur peut perdre face à une variable auxiliaire plus faible
mais mesurée précisément.** Lorsque les deux modes ne s'accordent pas sur
les variables auxiliaires à conserver, l'application le signale
explicitement — ce désaccord est l'un des éléments les plus instructifs
que vous puissiez montrer à un stagiaire.

## 6. Interpréter les diagnostics et le verdict — que faire lorsque le modèle ne doit pas être considéré comme fiable

**Lisez le verdict avant toute autre chose sur l'écran Diagnostics et
rapport, ou dans le panneau des domaines signalés du tableau de bord.** Il
est placé en premier délibérément.

Vous verrez l'un des deux titres suivants :

- **« Qualité du modèle : réussit les deux contrôles »** — le modèle ne
  présente pas de biais significatif par rapport aux estimations directes,
  et offre une réduction réelle et non négligeable du CV par rapport à
  l'estimation directe. Vous pouvez néanmoins vouloir consulter les
  classes de qualité par domaine individuel (ci-dessous) avant de publier
  un chiffre précis.
- **« Qualité du modèle : ne faites pas confiance à ce modèle sans travail
  supplémentaire »** — l'un des deux contrôles suivants, ou les deux, a
  échoué :
  - **Le diagnostic de biais a échoué** : la régression de vos estimations
    directes sur les estimations de votre modèle donne une pente
    significativement différente de 1, ou une ordonnée à l'origine
    significativement différente de 0 — plus que ce que le seul hasard
    expliquerait. En termes simples, le modèle surestime ou sous-estime de
    façon systématique, d'une manière qui n'est pas simplement l'artefact
    de la précision propre à un modèle bien ajusté (l'application recherche
    un écart *concrètement* significatif, pas seulement statistiquement
    détectable, précisément pour ne pas crier au loup sur un modèle qui
    est, en pratique, tout à fait convenable).
  - **Le gain d'efficacité est négligeable** : la réduction médiane du CV
    du modèle, comparée aux estimations directes, tombe en dessous d'un
    seuil configuré. En termes simples, se donner la peine d'ajuster un
    modèle ne vous a pas réellement apporté davantage de précision.

**Que faire lorsque vous voyez le verdict d'échec :**

1. **Ne publiez pas les chiffres tels quels, et ne les présentez pas avec
   la même assurance que vous accorderiez à un modèle qui réussit.** Le
   rapport le dit explicitement : chaque chiffre reste numériquement
   exact, mais aucun d'eux ne constitue une preuve que le modèle est apte
   à la publication ou à un usage politique.
2. **Vérifiez si la variable auxiliaire a réellement un sens**, pas
   seulement si elle était pratique à obtenir sur le plan administratif.
   `inst/extdata/example_problematic_no_signal.csv` existe précisément
   pour montrer qu'une variable auxiliaire d'apparence plausible mais sans
   pertinence produit exactement cet échec.
3. **Remarquez que le diagnostic de biais et le diagnostic d'efficacité
   peuvent diverger.** Un modèle peut réussir le contrôle de biais tout en
   échouant sur l'efficacité — cela se produit lorsque le modèle s'est
   fortement rapproché de l'estimation directe partout, ce qui le fait
   paraître sans biais presque par construction, sans pour autant apporter
   de précision réelle. C'est exactement pourquoi le verdict examine **les
   deux** contrôles plutôt qu'un seul : se fier au seul contrôle de biais
   aurait manqué le véritable problème de ce modèle.
4. **Retournez à la sélection des auxiliaires** et essayez une autre
   variable auxiliaire, plus plausible, ou mettez en exclusion forcée
   celle qui n'aide pas.
5. **Consultez les classes de qualité par domaine individuel** dans tous
   les cas — même dans un modèle qui réussit globalement, des domaines
   individuels peuvent tomber dans les bandes de CV « Publier avec
   prudence » ou « Non recommandé » (les valeurs par défaut sont CV ≤ 20 %
   publiable, 20-33 % à publier avec prudence, au-delà de 33 % non
   recommandé — ajustables, non normatives).
6. **Ne traitez jamais l'estimation d'un domaine hors échantillon comme
   équivalente à celle d'un domaine dans l'échantillon.** Elle repose
   entièrement sur le modèle, sans estimation directe à laquelle la
   comparer ; l'application les signale partout.

Au-delà du verdict principal, l'écran des diagnostics et le rapport
montrent également : le résumé des données, les résultats du modèle
(coefficients, variance de l'effet aléatoire, R² FH), les diagnostics du
modèle (contrôles de normalité sur les résidus standardisés, et les
domaines à forte influence via un analogue de la distance de Cook — un
domaine qui, seul, détermine largement l'ajustement), un nuage de points
du diagnostic de biais avec la ligne à 45 degrés, une comparaison
d'efficacité avec la réduction de la RRMSE agrégée, et le graphique de
rétrécissement **[à vérifier]** montrant que les domaines à taille
d'échantillon réalisée plus faible se rapprochent davantage de la
prédiction du modèle.

## 7. Pour aller plus loin

- `inst/extdata/README.md` et les trois codebooks — les jeux de données
  d'exemple fournis, avec ce que chacun démontre précisément et comment le
  charger.
- `TRAINING-EXERCISES-FR.md` — une feuille d'exercices de cours construite
  autour du contraste entre le mode recensement et le mode enquête, et
  entre un modèle propre et un modèle problématique.
- `docs/METHODS.md` — le raisonnement méthodologique derrière les
  estimateurs, le critère de sélection et les diagnostics, si vous
  souhaitez comprendre le « pourquoi » derrière ce que ce guide vous
  demande de faire.
