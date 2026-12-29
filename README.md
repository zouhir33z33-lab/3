# EPS Assistant — reconstruction Flutter (v1.2.0)

Reconstruction de l'application Android d'origine (`dz.eps.assistant.eps_assistant`)
à partir de l'APK (assets, schéma SQLite, structure) et de la vidéo d'utilisation.

## Compiler l'APK gratuitement avec GitHub
1. Créez un dépôt GitHub et poussez **tout** ce dossier.
2. Onglet **Actions** → « Build APK » → *Run workflow* (ou push sur `main`).
3. Téléchargez l'artefact `EPS_Assistant_apk` (fichier `app-release.apk`) en fin d'exécution.

Le dossier `android/` n'est pas versionné : le workflow le génère
(`flutter create` + `scripts/patch_android.sh` : permissions, nom) puis construit l'APK.
Si le build échoue, copiez le message d'erreur du journal Actions.

## Structure
```
lib/
  main.dart            point d'entrée (onboarding → navigation)
  constants/           niveaux, périodes, statuts par défaut, listes d'incident
  models/              12 modèles (un par table SQLite)
  services/            SQLite, dépôts, PDF (HTML→PDF), sauvegarde ZIP, reset
  providers/           Riverpod (langue, thème, classes, élèves, emploi du temps…)
  screens/             écrans (emploi du temps, appel, classes, notes, clôture, fiches, incidents, paramètres)
  widgets/             feuilles modales, export, sélecteur de date
  themes/ utils/ routes/ animations/
assets/ images/ fonts/ (logo, icône, Arial) — repris tels quels de l'APK
```

## Ce qui est volontairement absent
- Système de licence (demande du propriétaire du projet).
- Verrouillage par code PIN (demande du propriétaire du projet).

## Limites connues (voir le rapport de livraison)
- Le code n'a pas pu être compilé ni exécuté dans l'environnement de conception.
- Écrans non reproduits faute de capture : historique des séances, statistiques de classe,
  matrice d'assiduité trimestrielle, menu ⋮ du planning (voir la liste dans le rapport).

## Import d'une classe depuis Excel
Écran d'une classe → icône « استيراد من Excel » (ou bouton si la classe est vide) :
choisir un fichier .xlsx/.csv (ou télécharger le modèle), vérifier les colonnes détectées
(nom, prénom, sexe, matricule), puis importer tous les élèves en une seule fois.
Les doublons (même nom + prénom) sont ignorés. L'ancien format .xls doit d'abord être
enregistré en .xlsx dans Excel.

## Génération des PDF
Les PDF (déclaration d'accident, rapport d'accident scolaire, bilan trimestriel, emploi du temps,
liste des dispensés, relevé de notes) sont dessinés avec le moteur de texte de Flutter
(`lib/services/pdf_canvas.dart`) puis assemblés avec le paquet `pdf` : la forme des lettres arabes
et le sens RTL sont gérés par Flutter, sans WebView. Chaque page est intégrée comme image
haute résolution (216 dpi).

## Onglet « الاختبارات » (tests)
Trimestre → classe → type d'évaluation (diagnostique / séance d'intégration / sommative) →
un sport du domaine physique (course de vitesse, saut en longueur, lancer du poids) et un du
domaine collectif (à venir). Deux essais par élève : chronomètre pour la course (l'essai 2 démarre
quand tous ont fini l'essai 1), saisie manuelle pour le saut et le lancer.

Course de vitesse : l'icône « soleil » de l'écran de saisie ouvre le mode terrain (plein écran sombre) :
chronomètre (démarrer / arrêter / remise à zéro) et statuts (مريض، غائب، بدون لباس رياضي، معفى).
Les élèves dispensés sont enregistrés automatiquement « معفى ».
