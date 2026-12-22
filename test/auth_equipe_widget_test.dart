import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tail_pro/core/database.dart';
import 'package:tail_pro/main.dart';
import 'package:tail_pro/models/permissions.dart';
import 'package:tail_pro/providers.dart';
import 'package:tail_pro/screens/equipe/equipe_screen.dart';
import 'package:tail_pro/services/atelier_service.dart';
import 'package:tail_pro/services/auth_service.dart';
import 'package:tail_pro/services/sync_service.dart';

import 'faux_notificateur.dart';

Future<void> _attendre(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
    await tester.pump(const Duration(milliseconds: 250));
  }
}

void main() {
  sqfliteFfiInit();

  testWidgets('parcours complet : inscription -> création atelier -> génération QR équipe',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final base = await tester.runAsync(() async {
      await initializeDateFormatting('fr');
      return AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    });
    final auth = AuthServiceMemoire();
    final atelier = AtelierServiceMemoire();
    final syncBackend = SyncBackendMemoire();
    addTearDown(() {
      auth.dispose();
      atelier.dispose();
    });

    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(base!),
        notificateurProvider.overrideWithValue(FauxNotificateur()),
        cloudAuthActiveProvider.overrideWithValue(true),
        authServiceProvider.overrideWithValue(auth),
        atelierServiceProvider.overrideWithValue(atelier),
        syncBackendProvider.overrideWithValue(syncBackend),
      ],
      child: const TailProApp(),
    ));
    await _attendre(tester);

    // 0. Carrousel de bienvenue affiché sur une nouvelle installation.
    expect(find.text('Clients & mesures sur mesure'), findsOneWidget);
    await tester.tap(find.text('Suivant'));
    await _attendre(tester);
    expect(find.text('Commandes, agenda & tickets QR'), findsOneWidget);
    await tester.tap(find.text('Suivant'));
    await _attendre(tester);
    expect(find.text('Partagez l\'atelier avec votre équipe'), findsOneWidget);
    await tester.tap(find.text('Commencer'));
    await _attendre(tester);

    // 1. Écran de connexion affiché.
    expect(find.text('Se connecter'), findsOneWidget);
    await tester.tap(find.text('Créer un compte'));
    await _attendre(tester);

    await tester.enterText(find.widgetWithText(TextFormField, 'Nom complet'), 'Issouf Chef');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Adresse email'),
      'issouf@atelier.bf',
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Mot de passe'), 'secret123');
    await tester.tap(find.text('Créer mon compte'));
    await _attendre(tester);

    // 2. Onboarding atelier affiché.
    expect(find.text('Configurer mon atelier'), findsOneWidget);
    expect(find.text('Scanner le QR code d\'invitation'), findsOneWidget);

    await tester.tap(find.text('Créer mon atelier').last);
    await _attendre(tester);

    // 3. Accueil ouvert avec bouton Équipe.
    expect(find.byTooltip('Équipe et QR code'), findsOneWidget);
    await tester.tap(find.byTooltip('Équipe et QR code'));
    await _attendre(tester);

    // 4. Écran Équipe -> Inviter par QR code.
    expect(find.byType(EquipeScreen), findsOneWidget);
    expect(find.text('Issouf Chef (vous)'), findsOneWidget);

    await tester.tap(find.text('Inviter un compte par QR code'));
    await _attendre(tester);

    // Choix du rôle Réceptionniste et génération du QR code.
    await tester.tap(find.text('Réceptionniste'));
    await tester.pump();
    await tester.ensureVisible(find.text('Générer le QR code d\'invitation'));
    await tester.tap(find.text('Générer le QR code d\'invitation'));
    await _attendre(tester);

    expect(find.text('Rôle attribué : Réceptionniste'), findsOneWidget);
    expect(find.text('Copier le lien'), findsOneWidget);
    expect(find.text('Révoquer ce QR code'), findsOneWidget);

    await tester.runAsync(base.close);
  });

  testWidgets('permissions granulaires : masque finances tout en gardant paramètres si autorisé',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final base = await tester.runAsync(() async {
      await initializeDateFormatting('fr');
      return AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    });

    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(base!),
        notificateurProvider.overrideWithValue(FauxNotificateur()),
        permissionsProvider.overrideWithValue(
          const PermissionsAtelier(
            voirFinances: false,
            gererParametres: true,
          ),
        ),
      ],
      child: const TailProApp(),
    ));
    await _attendre(tester);

    // Le bouton Paramètres est visible grâce à gererParametres: true,
    // tandis que l'aperçu Finances est masqué car voirFinances: false.
    expect(find.byTooltip('Paramètres'), findsOneWidget);
    expect(find.text('Finances du mois'), findsNothing);

    await tester.runAsync(base.close);
  });
}
