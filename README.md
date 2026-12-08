# Tail Pro

Application Android pour les ateliers de couture : fiches clients, prises de mesures,
commandes, catalogue de modèles, agenda des livraisons et des essayages.

L'appli fonctionne **sans Internet** : toutes les données restent sur le téléphone,
dans une base SQLite. L'interface est entièrement en français et les montants sont
en FCFA.

## Fonctionnalités

**Clients et mesures**
- Fiche client : photo, téléphone, quartier, note. On peut l'archiver.
- Statut affiché dans la liste des clients : en retard, prête, en couture, livrée.
- Prise de mesures selon trois gabarits (homme, femme, enfant), avec un historique.
  Une alerte signale une valeur hors des plages habituelles.
- Champs de mesure modifiables : ajouter, renommer, masquer.

**Commandes**
- Modèle choisi **dans le catalogue** ou **en photo** (appareil photo ou galerie).
  Un modèle photographié peut ensuite être ajouté au catalogue.
- Plusieurs tissus par commande, chacun avec sa provenance (client ou atelier),
  une photo et une précision (« doublure »…).
- Statuts : En couture → Prête → Livrée, ou Annulée.
- Prix, avance, reste à payer et encaissement des paiements.
- Message WhatsApp au client, pour annoncer la date ou dire que la commande est prête.

**Date de livraison**
- Comptée en jours de travail à partir de la **date de prise de mesures**. Sans
  mesures, elle part de la date de commande.
- Elle tient compte du délai de chaque modèle, des pièces supplémentaires, des jours
  fériés, des périodes de forte demande (Tabaski, fêtes…) et du nombre de livraisons
  possibles par jour.
- Le couturier peut toujours fixer la date à la main : l'appli avertit mais ne bloque jamais.

**Agenda et rappels**
- Retards, livraisons à venir, rendez-vous d'essayage ou de prise de mesures.
- Notifications sur le téléphone : un récapitulatif chaque matin (7 h 30 par défaut)
  et un rappel avant chaque rendez-vous.

**Sauvegarde**
- Export d'un fichier `.zip` (base et photos), envoyé par le partage Android
  (Drive, WhatsApp…).
- Restauration de ce fichier, avec une copie de secours automatique pour revenir
  en arrière.

**Sécurité**
- Code PIN facultatif, demandé à l'ouverture et après quelques minutes passées hors
  de l'appli.
- Plusieurs comptes sur le même téléphone, chacun avec un rôle :

  | Action | Administrateur | Employé |
  |---|:---:|:---:|
  | Clients, mesures, commandes, agenda, catalogue | ✓ | ✓ |
  | Supprimer (client, commande, modèle, rendez-vous) | ✓ | — |
  | Paramètres, sauvegarde et restauration | ✓ | — |
  | Prix, avances, reste à payer, paiements | ✓ | — |

- Les codes ne sont jamais enregistrés en clair, seulement leur empreinte (SHA-256
  avec un sel). Un **code de secours** permet à un administrateur de choisir un
  nouveau code PIN s'il oublie le sien.
- Le code PIN protège l'accès à l'appli mais **ne chiffre pas** les données. La
  sauvegarde `.zip` contient toutes les données : la partager avec prudence.

## Technique

| Sujet | Choix |
|---|---|
| Framework | Flutter (Dart ≥ 3.13) |
| État | Riverpod 3, sans génération de code |
| Base de données | sqflite (SQLite), schéma en version 8 |
| Notifications | flutter_local_notifications et timezone (alarmes non exactes) |
| Sauvegarde | archive, share_plus, file_picker |
| Codes PIN | crypto (SHA-256) |
| Photos | image_picker |

### Organisation du code

```
lib/
  core/          base de données (schéma, migrations) et mise en forme
  models/        client, mesure, commande, modèle, rendez-vous, paramètres, utilisateur
  repositories/  accès à la base, un fichier par table principale
  services/      calculs sans écran : date de livraison, rappels, sauvegarde, codes PIN, photos
  screens/       écrans, rangés par onglet (clients, commandes, agenda, modèles, paramètres, sécurité)
  providers.dart fournisseurs Riverpod et fonctions de rafraîchissement
  main.dart      thème bleu et blanc, démarrage, remplacement de la base après une restauration
test/            tests unitaires et tests d'écran
```

### Base de données

Toute évolution du schéma passe par une **migration** (`onUpgrade` dans
`lib/core/database.dart`), car l'appli est déjà installée avec de vraies données.
Il ne faut jamais supprimer ni recréer une table existante.

| Version | Changement |
|---|---|
| v2 | notes sur les commandes et rendez-vous, modèles archivables |
| v3 | photos du modèle propres à chaque commande |
| v4 | plusieurs tissus par commande (colonne JSON `tissus`) |
| v5 | l'étape « Enregistrée » est fusionnée avec « En couture » |
| v6 | réglages des notifications |
| v7 | code de secours des administrateurs, délai avant verrouillage |
| v8 | préparation de la synchronisation : `uid`, `maj`, `envoye` et table `suppressions`, tenus à jour par des déclencheurs SQLite |

## Développement

```bash
flutter pub get          # installer les dépendances
flutter analyze          # analyse du code
flutter test             # tests (unitaires et écrans)
flutter run              # lancer sur un téléphone branché
flutter build apk        # générer l'APK
```

Les tests utilisent `sqflite_common_ffi` (base en mémoire). Les tests d'écran
tournent à la taille d'un Samsung Galaxy A05 (360 points de large).

Pour régénérer l'icône de l'appli : `dart run flutter_launcher_icons`.

Remarque : `compileSdk` est fixé à la main à 37 dans `android/app/build.gradle.kts`
(au lieu de `flutter.compileSdkVersion`). Ne pas revenir dessus sans vérifier que
l'APK se compile toujours.

### Sur les téléphones Samsung

Si les rappels n'arrivent pas : Paramètres du téléphone › Batterie › Limites
d'utilisation en arrière-plan, et vérifier que Tail Pro n'est pas « en veille ».

## À venir

- **Partage entre téléphones** : chaque employé utiliserait son propre téléphone avec
  les mêmes données. Il faudra une synchronisation en ligne (Firebase ou Supabase).
- **Avant toute diffusion** : clé de signature et description dans `pubspec.yaml`.
  L'identifiant de l'appli est définitif depuis le 08/12/2026 : `com.issouft.tailpro`
  (ne plus le changer, Firebase y est lié).
