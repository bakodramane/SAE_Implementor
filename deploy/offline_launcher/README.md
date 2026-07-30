# SAE_Implementor -- offline launcher / lanceur hors ligne

**EN:** This folder starts a local copy of SAE_Implementor on your own
computer, with no internet connection required.

**FR :** Ce dossier demarre une copie locale de SAE_Implementor sur votre
ordinateur, sans connexion internet requise.

## Folder layout you should have / structure de dossiers attendue

```
SAE_Implementor/              (the folder you unzipped / le dossier decompresse)
  site/                       (the application itself -- do not open files here directly)
  offline_launcher/
    Start-SAE-Implementor.bat  <-- double-click this / double-cliquez ici
    run_server.R
    README.md                  (this file / ce fichier)
```

## How to start it / Comment demarrer

**EN**
1. Unzip the whole `SAE_Implementor` folder to your computer (e.g. to your
   Desktop, or run it directly from a USB drive).
2. Open the `offline_launcher` folder and double-click
   **`Start-SAE-Implementor.bat`**.
3. A black command window will open and, after a few seconds, your web
   browser will open automatically to the application. **Keep the black
   window open** for as long as you are using the application -- closing it
   stops the local server. Closing just the browser tab is fine; you can
   reopen `http://127.0.0.1:7654/` in a new tab without restarting the
   launcher.
4. When you are finished, close the black command window (or press
   `Ctrl+C` inside it) to stop the local server.

**FR**
1. Decompressez tout le dossier `SAE_Implementor` sur votre ordinateur (par
   exemple sur le Bureau), ou executez-le directement depuis une cle USB.
2. Ouvrez le dossier `offline_launcher` et double-cliquez sur
   **`Start-SAE-Implementor.bat`**.
3. Une fenetre noire de commande s'ouvrira et, apres quelques secondes,
   votre navigateur web s'ouvrira automatiquement sur l'application.
   **Laissez la fenetre noire ouverte** tant que vous utilisez
   l'application -- la fermer arrete le serveur local. Fermer seulement
   l'onglet du navigateur ne pose pas de probleme ; vous pouvez rouvrir
   `http://127.0.0.1:7654/` dans un nouvel onglet sans redemarrer le
   lanceur.
4. Lorsque vous avez termine, fermez la fenetre noire de commande (ou
   appuyez sur `Ctrl+C` a l'interieur) pour arreter le serveur local.

## Requirements / Prerequis

**EN:** This computer needs either **R** (recommended -- the version this
tool was tested with) with the **httpuv** package installed, or **Python
3**, already installed before the training session. Nothing else needs
internet access once that is in place -- the application itself runs
entirely inside your browser and never contacts the internet. Ask your
training coordinator or IT support if you are not sure whether this is
already set up; see `docs/phase-8/USB-DISTRIBUTION.md` in the full project
repository for the coordinator-facing setup and duplication instructions.

**FR :** Cet ordinateur a besoin soit de **R** (recommande -- la version
avec laquelle cet outil a ete teste) avec le package **httpuv** installe,
soit de **Python 3**, deja installe avant la session de formation. Rien
d'autre n'a besoin d'un acces internet une fois cela en place --
l'application elle-meme s'execute entierement dans votre navigateur et ne
contacte jamais internet. Demandez a votre coordinateur de formation ou a
votre support informatique si vous n'etes pas sur que cela soit deja en
place ; voir `docs/phase-8/USB-DISTRIBUTION.md` dans le depot complet du
projet pour les instructions de preparation et de duplication destinees au
coordinateur.

## Troubleshooting / Depannage

**EN**
- *Nothing opens in the browser.* Manually open `http://127.0.0.1:7654/`.
- *"Neither R nor Python was found."* R or Python 3 must be installed on
  this machine first -- see Requirements above.
- *The page looks broken or half-loaded.* Wait -- the first load can take
  up to about 30 seconds while the application's statistical engine loads;
  this is normal and only happens once per browser session (see
  `docs/phase-0/PERFORMANCE.md`).

**FR**
- *Rien ne s'ouvre dans le navigateur.* Ouvrez manuellement
  `http://127.0.0.1:7654/`.
- *« Neither R nor Python was found. »* R ou Python 3 doit d'abord etre
  installe sur cette machine -- voir Prerequis ci-dessus.
- *La page semble cassee ou a moitie chargee.* Patientez -- le premier
  chargement peut prendre jusqu'a environ 30 secondes le temps que le
  moteur statistique de l'application se charge ; c'est normal et ne se
  produit qu'une fois par session de navigateur (voir
  `docs/phase-0/PERFORMANCE.md`).
