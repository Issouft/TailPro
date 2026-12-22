import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tail_pro/core/database.dart';
import 'package:tail_pro/core/format.dart';
import 'package:tail_pro/core/icons/app_icons.dart';
import 'package:tail_pro/main.dart';
import 'package:tail_pro/models/client.dart';
import 'package:tail_pro/models/commande.dart';
import 'package:tail_pro/models/mesure.dart';
import 'package:tail_pro/models/modele.dart';
import 'package:tail_pro/models/utilisateur.dart';
import 'package:tail_pro/providers.dart';
import 'package:tail_pro/repositories/client_repository.dart';
import 'package:tail_pro/repositories/commande_repository.dart';
import 'package:tail_pro/repositories/utilisateur_repository.dart';
import 'package:tail_pro/repositories/mesure_repository.dart';
import 'package:tail_pro/repositories/modele_repository.dart';
import 'package:tail_pro/screens/commandes/commande_form_screen.dart';
import 'package:tail_pro/screens/parametres/champs_mesure_screen.dart';
import 'package:tail_pro/screens/home_shell.dart';
import 'package:tail_pro/screens/parametres/parametres_screen.dart';

import 'faux_notificateur.dart';

/// Notifications du dernier test lancé.
late FauxNotificateur notificateur;

List<dynamic> surcharges(AppDatabase base) {
  notificateur = FauxNotificateur();
  return [
    databaseProvider.overrideWithValue(base),
    notificateurProvider.overrideWithValue(notificateur),
  ];
}

/// sqflite passe par de vrais futures : on les laisse s'exécuter, puis on redessine.
/// (pas de pumpAndSettle : les indicateurs de chargement l'empêchent de se stabiliser)
Future<void> attendre(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 400));
  }
}

void main() {
  testWidgets('créer un client depuis l\'onglet Clients', (tester) async {
    sqfliteFfiInit();
    // Écran de téléphone (le formulaire ne tient pas dans le 800×600 par défaut).
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final base = await tester.runAsync(() async {
      await initializeDateFormatting('fr');
      return AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    });

    await tester.pumpWidget(ProviderScope(
      overrides: [...surcharges(base!)],
      child: const TailProApp(),
    ));
    await attendre(tester);

    await tester.tap(find.text('Clients').last);
    await attendre(tester);
    expect(find.textContaining('Aucun client'), findsOneWidget);

    await tester.tap(find.byIcon(AppIcons.personAdd));
    await attendre(tester);
    await tester.enterText(find.widgetWithText(TextFormField, 'Nom *'), 'OUEDRAOGO');
    await tester.enterText(find.widgetWithText(TextFormField, 'Prénom'), 'Awa');
    await tester.tap(find.text('Enregistrer'));
    await attendre(tester);

    // Après création, la fiche client s'ouvre.
    expect(find.text('Awa OUEDRAOGO'), findsWidgets);
    expect(find.text('Prendre les mesures'), findsOneWidget);

    await tester.runAsync(base.close);
  });

  testWidgets('nouvelle commande : date conseillée à partir des mesures', (tester) async {
    sqfliteFfiInit();
    // Écran d'un Samsung Galaxy A05 : 720 × 1600, soit 360 points de large.
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final base = await tester.runAsync(() async {
      await initializeDateFormatting('fr');
      final b = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
      final clientId = await ClientRepository(b.db).enregistrer(
        Client(nom: 'SAWADOGO', prenom: 'Issa', creeLe: DateTime(2026, 1, 1)),
      );
      final champ = (await MesureRepository(b.db).champs('homme')).first;
      await MesureRepository(b.db).enregistrerPrise(PriseMesure(
        clientId: clientId,
        gabarit: 'homme',
        date: DateTime.now(),
        valeurs: [ValeurMesure(champId: champ.id!, valeur: 40)],
      ));
      await ModeleRepository(b.db).enregistrer(
        Modele(nom: 'Boubou', categorie: 'Homme', delaiJours: 3, prixIndicatif: 12000, creeLe: DateTime(2026, 1, 1)),
      );
      return b;
    });

    await tester.pumpWidget(ProviderScope(
      overrides: [...surcharges(base!)],
      child: const TailProApp(),
    ));
    await attendre(tester);

    await tester.tap(find.text('Nouvelle commande'));
    await attendre(tester);
    await tester.tap(find.text('Issa SAWADOGO'));
    await attendre(tester);

    final defilement = find
        .descendant(of: find.byType(CommandeFormScreen), matching: find.byType(Scrollable))
        .first;
    // Petit écran : les blocs du bas ne sont construits qu'une fois à l'écran.
    Future<void> voir(Finder f) => tester.scrollUntilVisible(f, 200, scrollable: defilement);

    // Du haut vers le bas du formulaire.
    expect(find.textContaining('Mesures du ${formatDateCourte(DateTime.now())}'), findsOneWidget);
    // Modèle : rien de choisi d'avance, puis photo OU catalogue.
    await voir(find.text('En photo'));
    expect(find.textContaining('Choisissez un modèle du catalogue'), findsOneWidget);
    expect(find.textContaining('Boubou'), findsNothing);
    await tester.tap(find.text('En photo'));
    await attendre(tester);
    expect(find.text('Photo du modèle'), findsOneWidget);
    expect(find.textContaining('Boubou'), findsNothing);

    await tester.tap(find.text('Du catalogue')); // aucune photo : pas de confirmation
    await attendre(tester);
    expect(find.text('Photo du modèle'), findsNothing);
    // Catalogue en grandes cartes : nom, catégorie et délai.
    await voir(find.text('Boubou'));
    expect(find.text('Homme · 3 j'), findsOneWidget);
    expect(find.textContaining('Faites glisser'), findsOneWidget);
    await tester.tap(find.text('Boubou'));
    await attendre(tester);

    // Repasser en photo retirerait Boubou : on demande, et « Annuler » le garde.
    await tester.scrollUntilVisible(find.text('En photo'), -200, scrollable: defilement);
    await tester.tap(find.text('En photo'));
    await attendre(tester);
    expect(find.text('Retirer les modèles du catalogue ?'), findsOneWidget);
    await tester.tap(find.text('Annuler'));
    await attendre(tester);
    expect(find.text('Choisi : Boubou'), findsOneWidget);
    expect(
      find.descendant(of: find.byKey(const ValueKey('modele-1')), matching: find.byIcon(Icons.check)),
      findsOneWidget,
    );

    // Parcourir en grand : on retire puis on rechoisit Boubou, sans quitter l'écran.
    await voir(find.text('Parcourir en grand'));
    await tester.tap(find.text('Parcourir en grand'));
    await attendre(tester);
    expect(find.text('Modèle 1 / 1'), findsOneWidget);
    expect(find.text('Homme · délai 3 jours'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('retirer-modele')));
    await attendre(tester);
    expect(find.text('Fermer'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('choisir-modele')));
    await attendre(tester);
    await tester.tap(find.text('Terminé (1)'));
    await attendre(tester);
    expect(find.text('Modèle 1 / 1'), findsNothing);
    await tester.scrollUntilVisible(find.text('Choisi : Boubou'), -100, scrollable: defilement);

    await voir(find.text('Tissu'));
    await voir(find.text('12000')); // prix repris du modèle
    await voir(find.textContaining('À partir des mesures du'));
    await voir(find.textContaining('Délai du modèle : 3 j'));
    // Remonter jusqu'aux tissus.
    await tester.scrollUntilVisible(find.text('Ajouter un tissu'), -200, scrollable: defilement);

    // Deux tissus : celui proposé d'office, plus une doublure fournie par l'atelier.
    final ajoutTissu = find.text('Ajouter un tissu');
    await voir(ajoutTissu);
    await tester.tap(ajoutTissu);
    await attendre(tester);
    await tester.scrollUntilVisible(find.text('Tissus (2)'), -200, scrollable: defilement);
    await voir(find.text('Tissu 2'));
    await voir(find.widgetWithText(TextField, 'Précision').last);
    await tester.enterText(find.widgetWithText(TextField, 'Précision').last, 'Doublure');
    final atelier = find.text('De l\'atelier').last;
    await tester.ensureVisible(atelier);
    await attendre(tester);
    await tester.tap(atelier);
    await attendre(tester);

    final enregistrer = find.text('Enregistrer la commande');
    await voir(enregistrer);
    await tester.tap(enregistrer);
    await attendre(tester);

    expect(find.text('Commande n° 1'), findsOneWidget);
    // Les rappels ont été reprogrammés avec la nouvelle livraison.
    expect(
      notificateur.programmes.last.map((r) => r.corps),
      contains('À livrer : Issa SAWADOGO'),
    );
    // Une commande validée part directement en couture.
    expect(find.text('Commencer la couture'), findsNothing);
    expect(find.text('Marquer comme prête'), findsOneWidget);
    final doublure = find.text('Tissu 2 · Doublure');
    await tester.scrollUntilVisible(doublure, 300, scrollable: find.byType(Scrollable).last);
    expect(find.text('Tissu 1'), findsOneWidget);
    expect(find.text('Fourni par l\'atelier'), findsOneWidget);
    expect(find.text('Apporté par le client'), findsOneWidget);

    // La commande apparaît dans l'onglet Commandes, filtre « En cours ».
    await tester.scrollUntilVisible(find.text('Marquer comme prête'), -300,
        scrollable: find.byType(Scrollable).last);
    Navigator.of(tester.element(find.text('Marquer comme prête'))).pop();
    await attendre(tester);
    await tester.tap(find.widgetWithText(NavigationDestination, 'Commandes'));
    await attendre(tester);
    final enCours = find.widgetWithText(ChoiceChip, 'En cours');
    expect(tester.widget<ChoiceChip>(enCours).selected, isTrue);
    expect(find.text('Issa SAWADOGO'), findsOneWidget);
    expect(find.textContaining('En couture'), findsOneWidget);

    await tester.runAsync(base.close);
  });

  testWidgets('après une restauration, toute l\'appli repart avec la nouvelle base', (tester) async {
    sqfliteFfiInit();
    final (avant, apres) = (await tester.runAsync(() async {
      await initializeDateFormatting('fr');
      // Deux fichiers distincts (deux ouvertures de « :memory: » donneraient la même base).
      final dossier = await Directory.systemTemp.createTemp('tail_pro_racine_');
      Future<AppDatabase> base(String prenom) async {
        final b = await AppDatabase.open(
            factory: databaseFactoryFfi, path: '${dossier.path}/$prenom.db');
        await ClientRepository(b.db)
            .enregistrer(Client(nom: 'TEST', prenom: prenom, creeLe: DateTime(2026, 1, 1)));
        return b;
      }

      return (await base('Avant'), await base('Après'));
    }))!;
    notificateur = FauxNotificateur();

    await tester.pumpWidget(TailProRacine(
      database: avant,
      surcharges: [notificateurProvider.overrideWithValue(notificateur)],
    ));
    await attendre(tester);
    await tester.tap(find.text('Clients').last);
    await attendre(tester);
    expect(find.text('Avant TEST'), findsOneWidget);

    final container = ProviderScope.containerOf(tester.element(find.byType(HomeShell)));
    container.read(remplacerBaseProvider)(apres);
    await attendre(tester);
    // Retour à l'accueil, avec les données de la nouvelle base.
    await tester.tap(find.text('Clients').last);
    await attendre(tester);
    expect(find.text('Après TEST'), findsOneWidget);
    expect(find.text('Avant TEST'), findsNothing);

    await tester.runAsync(() async {
      await avant.close();
      await apres.close();
    });
  });

  testWidgets('Paramètres : tester puis couper les notifications', (tester) async {
    sqfliteFfiInit();
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final base = await tester.runAsync(() async {
      await initializeDateFormatting('fr');
      return AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    });

    await tester.pumpWidget(ProviderScope(
      overrides: [...surcharges(base!)],
      child: const MaterialApp(home: ParametresScreen()),
    ));
    await attendre(tester);
    final liste = find.byType(Scrollable).first;

    final essai = find.text('Tester une notification');
    await tester.scrollUntilVisible(essai, 300, scrollable: liste);
    expect(find.textContaining('Chaque jour à 07:30'), findsOneWidget);
    expect(find.text('1 heure avant'), findsOneWidget);
    expect(find.text('Notifications bloquées'), findsNothing);
    await tester.tap(essai);
    await attendre(tester);
    expect(notificateur.essais, 1);

    final interrupteur = find.widgetWithText(SwitchListTile, 'Rappels sur le téléphone');
    await tester.scrollUntilVisible(interrupteur, -200, scrollable: liste);
    await attendre(tester);
    await tester.tap(find.descendant(of: interrupteur, matching: find.byType(Switch)));
    await attendre(tester);
    expect(find.text('Tester une notification'), findsNothing);
    final enregistrer = find.text('Enregistrer les paramètres');
    await tester.scrollUntilVisible(enregistrer, 200, scrollable: liste);
    await tester.tap(enregistrer);
    await attendre(tester);

    final p = await tester.runAsync(() => base.db.query('parametres'));
    expect(p!.single['notif_actives'], 0);
    expect(notificateur.programmes.last, isEmpty);

    await tester.runAsync(base.close);
  });

  testWidgets('Paramètres : ajouter puis renommer un champ de mesure', (tester) async {
    sqfliteFfiInit();
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final base = await tester.runAsync(() async {
      await initializeDateFormatting('fr');
      return AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    });

    await tester.pumpWidget(ProviderScope(
      overrides: [...surcharges(base!)],
      child: const MaterialApp(home: ChampsMesureScreen()),
    ));
    await attendre(tester);

    await tester.tap(find.text('Mesure'));
    await attendre(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Nom de la mesure'), 'Tour de cheville');
    await tester.tap(find.text('OK'));
    await attendre(tester);
    // Avant la correction : « TextEditingController was used after being disposed ».
    expect(tester.takeException(), isNull);
    expect(find.text('Nouvelle mesure (Femme)'), findsNothing);

    final liste = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(find.text('Tour de cheville'), 300, scrollable: liste);
    final champs = await tester.runAsync(() => MesureRepository(base.db).champs('femme'));
    expect(champs!.last.libelle, 'Tour de cheville');

    // Renommer passe par la même boîte de dialogue.
    await tester.tap(find.descendant(
      of: find.widgetWithText(SwitchListTile, 'Tour de cheville'),
      matching: find.byIcon(Icons.edit_outlined),
    ));
    await attendre(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Nom de la mesure'), 'Cheville');
    await tester.tap(find.text('OK'));
    await attendre(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Cheville'), findsOneWidget);

    await tester.runAsync(base.close);
  });

  testWidgets('code PIN : l\'employé ne voit ni l\'argent ni les paramètres', (tester) async {
    sqfliteFfiInit();
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final base = await tester.runAsync(() async {
      await initializeDateFormatting('fr');
      final b = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
      final comptes = UtilisateurRepository(b.db);
      await comptes.definirPin((await comptes.liste()).single.id!, '1234');
      await comptes.ajouter(nom: 'Moussa', role: Utilisateur.roleEmploye, pin: '5678');
      final clientId = await ClientRepository(b.db)
          .enregistrer(Client(nom: 'KABORE', prenom: 'Fati', telephone: '70123456', creeLe: DateTime(2026, 1, 1)));
      await CommandeRepository(b.db).enregistrer(Commande(
        clientId: clientId,
        dateCommande: DateTime.now(),
        dateRdv: DateTime.now(),
        prixTotal: 15000,
        avance: 5000,
      ));
      return b;
    });

    await tester.pumpWidget(ProviderScope(
      overrides: [...surcharges(base!)],
      child: const TailProApp(),
    ));
    await attendre(tester);

    Future<void> taper(String code) async {
      for (final c in code.split('')) {
        await tester.tap(find.text(c));
        await tester.pump();
      }
      await tester.tap(find.byIcon(Icons.check));
      await attendre(tester);
    }

    // À l'ouverture : l'écran du code, rien d'autre.
    expect(find.text('Code PIN de Administrateur'), findsOneWidget);
    expect(find.text('Fati KABORE'), findsNothing);
    await tester.tap(find.text('Moussa'));
    await attendre(tester);
    await taper('1111');
    expect(find.text('Code PIN incorrect'), findsOneWidget);
    await taper('5678');

    // Employé : la livraison du jour, sans montant ni paramètres.
    expect(find.text('Fati KABORE'), findsOneWidget);
    expect(find.byTooltip('Paramètres'), findsNothing);
    expect(find.textContaining('Reste'), findsNothing);
    await tester.tap(find.text('Fati KABORE'));
    await attendre(tester);
    expect(find.text('Commande n° 1'), findsOneWidget);
    expect(find.text('Prix total'), findsNothing);
    expect(find.text('Encaisser un paiement'), findsNothing);
    expect(find.textContaining('reçu'), findsNothing);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await attendre(tester);
    expect(find.text('Modifier'), findsOneWidget);
    expect(find.text('Supprimer'), findsNothing);
    await tester.tapAt(const Offset(10, 10)); // ferme le menu
    await attendre(tester);
    Navigator.of(tester.element(find.text('Commande n° 1'))).pop();
    await attendre(tester);

    // Changer d'utilisateur : l'administrateur voit tout.
    await tester.tap(find.byTooltip('Compte'));
    await attendre(tester);
    expect(find.text('Moussa · Employé'), findsOneWidget);
    await tester.tap(find.text('Verrouiller / changer d\'utilisateur'));
    await attendre(tester);
    expect(find.text('Code PIN de Moussa'), findsOneWidget); // dernière personne, choisie d'office
    await tester.tap(find.text('Administrateur'));
    await attendre(tester);
    await taper('1234');
    expect(find.byTooltip('Paramètres'), findsOneWidget);
    // Le reste à payer de la commande, et celui du mois sur la carte « Finances du mois ».
    expect(find.text('Finances du mois'), findsOneWidget);
    expect(find.textContaining('Reste'), findsWidgets);

    // Encaisser une partie en mobile money : visible dans l'historique.
    await tester.tap(find.text('Fati KABORE'));
    await attendre(tester);
    final fiche = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(find.text('Paiements reçus'), 200, scrollable: fiche);
    await tester.ensureVisible(find.text('Encaisser un paiement'));
    await attendre(tester);
    await tester.tap(find.text('Encaisser un paiement'));
    await attendre(tester);
    final montant = find.widgetWithText(TextField, 'Montant');
    await tester.enterText(montant, '99000');
    await tester.tap(find.text('Encaisser'));
    await attendre(tester);
    expect(find.textContaining('Reste à payer : '), findsOneWidget); // trop : refusé
    await tester.enterText(montant, '4000');
    await tester.tap(find.text('Mobile money'));
    await tester.pump();
    await tester.tap(find.text('Encaisser'));
    await attendre(tester);
    expect(tester.takeException(), isNull);
    final ligne = find.textContaining('Mobile money · reçu par Administrateur');
    await tester.scrollUntilVisible(ligne, 100, scrollable: fiche);

    await tester.scrollUntilVisible(find.text('Envoyer le reçu (WhatsApp)'), 100, scrollable: fiche);

    // Saisi par erreur : supprimé après confirmation.
    final corbeille = find.descendant(
        of: find.byKey(const ValueKey('paiement-2')), matching: find.byType(IconButton));
    await tester.ensureVisible(corbeille);
    await attendre(tester);
    await tester.tap(corbeille);
    await attendre(tester);
    await tester.tap(find.text('Supprimer'));
    await attendre(tester);
    expect(ligne, findsNothing);
    expect(
      (await tester.runAsync(() => CommandeRepository(base.db).parId(1)))!.reste,
      10000,
    );

    await tester.runAsync(base.close);
  });

  testWidgets('Paramètres : choisir son code PIN puis créer un compte employé', (tester) async {
    sqfliteFfiInit();
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final base = await tester.runAsync(() async {
      await initializeDateFormatting('fr');
      return AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    });

    // Sans code PIN, l'appli s'ouvre directement, en administrateur.
    await tester.pumpWidget(ProviderScope(
      overrides: [...surcharges(base!)],
      child: const TailProApp(),
    ));
    await attendre(tester);
    expect(find.byTooltip('Compte'), findsNothing);
    await tester.tap(find.byTooltip('Paramètres'));
    await attendre(tester);
    final securite = find.text('Utilisateurs et code PIN');
    await tester.scrollUntilVisible(securite, 300,
        scrollable: find
            .descendant(of: find.byType(ParametresScreen), matching: find.byType(Scrollable))
            .first);
    await tester.tap(securite);
    await attendre(tester);
    expect(find.text('Pas de code PIN'), findsOneWidget);
    expect(find.text('Ajouter un compte'), findsNothing);

    await tester.tap(find.text('Choisir mon code PIN'));
    await attendre(tester);
    final pin = find.widgetWithText(TextField, 'Code PIN (4 à 6 chiffres)');
    final confirmation = find.widgetWithText(TextField, 'Retapez le code PIN');
    await tester.enterText(pin, '2468');
    await tester.enterText(confirmation, '2469');
    await tester.tap(find.text('Valider'));
    await attendre(tester);
    expect(find.text('Les deux codes ne sont pas identiques.'), findsOneWidget);
    await tester.enterText(confirmation, '2468');
    await tester.tap(find.text('Valider'));
    await attendre(tester);
    expect(find.text('Code de secours'), findsOneWidget);
    await tester.tap(find.text('Je l\'ai noté'));
    await attendre(tester);
    expect(tester.takeException(), isNull);

    var comptes = await tester.runAsync(() => UtilisateurRepository(base.db).liste());
    expect(verrouActif(comptes!), isTrue);
    expect(comptes.single.secours, isNotNull);
    expect(find.text('Pas de code PIN'), findsNothing);

    await tester.tap(find.text('Ajouter un compte'));
    await attendre(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Nom'), 'Moussa');
    await tester.enterText(pin, '1357');
    await tester.enterText(confirmation, '1357');
    await tester.tap(find.text('Valider'));
    await attendre(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Moussa'), findsOneWidget);
    expect(find.text('Employé'), findsOneWidget);
    comptes = await tester.runAsync(() => UtilisateurRepository(base.db).liste());
    expect(comptes!.last.pinCorrect('1357'), isTrue);

    await tester.runAsync(base.close);
  });
}
