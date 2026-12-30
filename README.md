# Crafts de la guilde « Danse avec les loots »

Annuaire des crafts de la guilde mis à jour toutes les demi-heures environ.

- **Changer les Pépites :** modifier `crafts_utiles.txt` (icône crayon), puis « Commit changes ». La mise à jour part aussitôt.
- **Changer les recettes manquantes :** les boutons « Tous » et « Manquants » du site montrent les recettes de `recettes_disponibles.txt` que personne ne connaît. Quand un raid ouvre, ajoute les siennes dans ce fichier.
- **Lancer une mise à jour à la main :** onglet Actions, « Mise à jour des crafts », « Run workflow ».
- Le dossier `donnees` est rempli automatiquement (icônes, fiches d'objets, numéros des messages Discord).

## Annonce des défis d'héritage

Toutes les 10 minutes environ, `defis_guilde.ps1` regarde les défis d'héritage de chaque membre et annonce les nouveaux dans le salon Discord du secret `DISCORD_WEBHOOK_DEFIS`.

- **Tester :** onglet Actions, « Défis d'héritage », « Run workflow », cocher la case d'essai.
- **Arrêter :** même page, bouton « ... », « Disable workflow ». Les crafts repassent alors à une mise à jour par heure environ.
- **Changer la cadence :** `MINUTES` et `CRAFTS_MINUTES` dans `.github/workflows/defis.yml`.
