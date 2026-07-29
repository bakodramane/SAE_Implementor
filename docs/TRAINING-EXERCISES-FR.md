# Feuille d'exercices de formation (français)

*[Training exercise sheet in English: `TRAINING-EXERCISES-EN.md`]*

À utiliser en cours en complément de `USER-GUIDE-FR.md`. Prévoyez environ
90 minutes pour les quatre exercices avec discussion. Chaque exercice
utilise l'un des trois jeux de données d'exemple fournis dans
`inst/extdata/` — téléversez le fichier indiqué dans chaque exercice tel
quel, sans modification, sauf indication contraire explicite.

## Avant de commencer

Ouvrez l'application et gardez `USER-GUIDE-FR.md` à portée de main. Vous
parcourrez les mêmes sept onglets pour chaque exercice : **Téléversement →
Correspondance des colonnes → Méthode → Sélection des auxiliaires →
Estimation → Diagnostics et rapport → Tableau de bord**.

## Exercice 1 — Le cas propre : `example_census_cereal_yield.csv`

**Objectif :** observer l'ensemble du pipeline fonctionner de bout en bout
sur un modèle bien comporté.

1. Téléversez `example_census_cereal_yield.csv`.
2. Correspondance : identifiant de domaine → `domain_id`, estimation
   directe → `direct_est`, variance d'échantillonnage ou erreur type →
   `direct_var` (en tant que **variance**), taille de l'échantillon par
   domaine → `n_domain`, variables auxiliaires → `cultivated_area_1000ha`.
3. Sur l'écran Méthode, choisissez *« Un recensement complet ou un
   registre administratif (valeurs connues avec exactitude) »*.
4. Sur l'écran Estimation, cliquez sur **« Exécuter l'estimation »**.
5. Sur l'écran Diagnostics et rapport, lisez le titre du verdict.

**Questions à discuter :**

- Que dit le verdict ? Cela correspond-il à ce que vous attendriez d'un
  jeu de données décrit comme « propre » ?
- Regardez le graphique de rétrécissement. Quels domaines restent les
  plus proches de leur propre estimation directe, et lesquels se
  rapprochent davantage de la prédiction du modèle ? Qu'ont ces domaines
  en commun ?
- Ouvrez le tableau de bord. Le panneau des domaines signalés est-il vide
  ou non ? Pourquoi ?

## Exercice 2 — Erreur de mesure et domaines hors échantillon : `example_survey_livestock_me.csv`

**Objectif :** observer ensemble le modèle avec erreur de mesure et le
traitement des domaines hors échantillon, et remarquer ce qui change et ce
qui ne change pas par rapport à l'exercice 1.

1. Téléversez `example_survey_livestock_me.csv`.
2. Correspondance : identifiant de domaine → `domain_id`, estimation
   directe → `direct_est`, variance d'échantillonnage ou erreur type →
   `direct_var` (en tant que **variance**), taille de l'échantillon par
   domaine → `n_domain`, variables auxiliaires → `fodder_area_ha`.
3. Sur l'écran Méthode, choisissez *« Une enquête par sondage ou un
   recensement par échantillonnage (les valeurs sont elles-mêmes des
   estimations) »*. Associez `fodder_area_ha` à `fodder_area_ha_var`
   lorsque cela vous est demandé.
4. Exécutez l'estimation, puis consultez les diagnostics et le tableau de
   bord.

**Questions à discuter :**

- Combien de domaines sont hors échantillon ? Retrouvez-les dans le
  tableau des estimations. Que voit-on pour leur estimation directe ? Et
  pour leur estimation du modèle ?
- Ouvrez le panneau des domaines signalés du tableau de bord. Les
  domaines hors échantillon y figurent-ils ? Quelle raison est donnée ?
- **Répétez maintenant l'étape 3, mais en choisissant l'option recensement
  au lieu de l'option enquête** (laissez la variable auxiliaire à
  `fodder_area_ha`, ignorez la demande d'association). Comparez les
  coefficients estimés et la variance de l'effet aléatoire avec ce que
  vous avez obtenu en mode enquête. Ce n'est pas la « bonne » façon
  d'exécuter ce jeu de données — c'est délibérément le mauvais choix, afin
  que vous constatiez vous-même pourquoi la question du mode auxiliaire de
  la section 4 du guide de l'utilisateur importe, plutôt que de simplement
  vous l'entendre dire.

## Exercice 3 — Quand le modèle ne doit pas être considéré comme fiable : `example_problematic_no_signal.csv`

**Objectif :** observer l'échec du verdict, et apprendre à comprendre
*pourquoi* plutôt que seulement *qu'*il a échoué.

1. Téléversez `example_problematic_no_signal.csv`.
2. Correspondance : identifiant de domaine → `domain_id`, estimation
   directe → `direct_est`, variance d'échantillonnage ou erreur type →
   `direct_var` (en tant que **variance**), taille de l'échantillon par
   domaine → `n_domain`, variables auxiliaires → `extension_staff`.
3. Sur l'écran Méthode, choisissez *« Un recensement complet ou un
   registre administratif (valeurs connues avec exactitude) »*.
4. Exécutez l'estimation, puis ouvrez Diagnostics et rapport. **Lisez le
   titre du verdict avant de faire défiler vers tout autre chiffre.**

**Questions à discuter :**

- Lequel des deux contrôles a échoué — biais, efficacité, ou les deux ?
  Que signifie cet échec précis en termes simples (voir la section 6 du
  guide de l'utilisateur) ?
- Examinez spécifiquement la pente et l'ordonnée à l'origine du diagnostic
  de biais. Ce contrôle a-t-il réussi ou échoué ici ? Si votre réponse
  vous surprend, relisez la remarque du fichier
  `example_problematic_no_signal_codebook.md` expliquant pourquoi un
  modèle peut réussir le contrôle de biais tout en étant, en réalité,
  inutile.
- Le fichier a-t-il échoué au **téléversement**, à la **validation**, ou
  a-t-il été chargé et validé proprement pour n'échouer qu'à l'étape des
  **diagnostics** ? Pourquoi cette distinction importe-t-elle pour la
  façon dont vous expliqueriez ce résultat à un collègue qui ne voit que
  le rapport final ?
- Si vous conseilliez le service ayant collecté ces données, que leur
  diriez-vous de faire différemment avant de recommencer ?

## Exercice 4 — Les trois côte à côte

**Objectif :** consolider le contraste entre les trois jeux de données.

Sans rien réexécuter, discutez en groupe :

1. Quel est le point commun vrai pour `example_census_cereal_yield.csv` et
   `example_survey_livestock_me.csv`, mais faux pour
   `example_problematic_no_signal.csv` ?
2. Quel est le point vrai pour `example_survey_livestock_me.csv` seul,
   mais pas pour les deux autres ?
3. Un stagiaire affirme : *« Le modèle a convergé sans erreur, donc les
   estimations doivent être bonnes. »* En vous appuyant sur ce que vous
   avez observé à l'exercice 3, expliquez pourquoi cette affirmation est
   fausse, et ce que vous vérifieriez à la place avant de faire confiance
   à un ensemble d'estimations sur petits domaines.
