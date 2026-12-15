import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tail_pro/core/database.dart';
import 'package:tail_pro/main.dart';
import 'package:tail_pro/models/utilisateur.dart';
import 'package:tail_pro/providers.dart';
import 'package:tail_pro/screens/parametres/parametres_screen.dart';
import 'package:tail_pro/services/atelier_en_ligne.dart';

import 'faux_atelier.dart';
import 'faux_notificateur.dart';

Future<void> attendre(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 400));
  }
}

/// Ouvre l'appli (sans code PIN : en administrateur) avec un faux atelier en ligne.
Future<AppDatabase> ouvrirAppli(WidgetTester tester, FauxAtelier atelier) async {
  sqfliteFfiInit();
  tester.view.physicalSize = const Size(720, 1600); // Samsung A05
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
      serviceAtelierProvider.overrideWithValue(atelier),
    ],
    child: const TailProApp(),
  ));
  await attendre(tester);
  return base;
}

/// Accueil › Paramètres › Atelier en ligne.
Future<void> allerAtelier(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Paramètres'));
  await attendre(tester);
  final entree = find.text('Atelier en ligne');
  await tester.scrollUntilVisible(entree, 300,
      scrollable: find
          .descendant(of: find.byType(ParametresScreen), matching: find.byType(Scrollable))
          .first);
  await tester.tap(entree);
  await attendre(tester);
}

void main() {
  group('codes d\'invitation', () {
    test('6 caractères, sans caractères qui se confondent', () {
      final hasard = Random(1);
      for (var i = 0; i < 200; i++) {
        final code = genererCode(hasard);
        expect(code.length, longueurCode);
        expect(verifierFormeCode(code), isNull);
        expect(code, isNot(matches(RegExp('[01OIL]'))));
      }
    });

    test('la saisie est nettoyée et vérifiée', () {
      expect(normaliserCode(' abc-23 4 '), 'ABC234');
      expect(verifierFormeCode('abc 234'), isNull);
      expect(verifierFormeCode(''), 'Tapez le code reçu du patron');
      expect(verifierFormeCode('ABC23'), 'Le code a 6 caractères');
      expect(verifierFormeCode('ABC230'), isNotNull); // 0 n'existe pas dans les codes
      expect(afficherCode('ABC234'), 'ABC 234');
    });

    test('expiration', () {
      final inv = InvitationAtelier(code: 'ABC234', expire: DateTime(2026, 12, 12, 10));
      expect(inv.expiree(DateTime(2026, 12, 12, 9)), isFalse);
      expect(inv.expiree(DateTime(2026, 12, 12, 10)), isTrue);
    });
  });

  test('erreurs Firebase traduites', () {
    expect(messageErreurFirebase('network-request-failed'), contains('Internet'));
    expect(messageErreurFirebase('invalid-credential'), 'E-mail ou mot de passe incorrect.');
    expect(messageErreurFirebase('email-already-in-use'), contains('Me connecter'));
    expect(messageErreurFirebase('bizarre'), contains('bizarre'));
    expect(verifierEmail('patron@exemple.com'), isNull);
    expect(verifierEmail('patron@'), isNotNull);
    expect(verifierMotDePasse('12345'), isNotNull);
    expect(verifierMotDePasse('123456'), isNull);
  });

  test('téléphone d\'employé : personne n\'y est administrateur', () {
    final atelier = FauxAtelier();
    final c = ProviderContainer(overrides: [serviceAtelierProvider.overrideWithValue(atelier)]);
    addTearDown(c.dispose);
    c.read(sessionProvider.notifier).ouvrir(
          const Utilisateur(id: 1, nom: 'Awa', role: Utilisateur.roleAdmin),
        );
    expect(c.read(estAdminProvider), isTrue);

    atelier.etat = const EtatAtelier(
      atelierId: 'a',
      nomAtelier: 'Atelier',
      role: roleEmployeAtelier,
      nom: 'Moussa',
    );
    c.invalidate(telephoneEmployeProvider);
    expect(c.read(estAdminProvider), isFalse);

    // Le téléphone du patron garde ses droits.
    atelier.etat = const EtatAtelier(
      atelierId: 'a',
      nomAtelier: 'Atelier',
      role: roleAdminAtelier,
      nom: 'Awa',
    );
    c.invalidate(telephoneEmployeProvider);
    expect(c.read(estAdminProvider), isTrue);
  });

  testWidgets('le patron crée l\'atelier puis invite un employé', (tester) async {
    final atelier = FauxAtelier();
    final base = await ouvrirAppli(tester, atelier);
    await allerAtelier(tester);
    expect(find.textContaining('n\'est relié à aucun atelier'), findsOneWidget);

    await tester.tap(find.text('Créer l\'atelier en ligne'));
    await attendre(tester);
    await tester.enterText(find.widgetWithText(TextFormField, 'Nom de l\'atelier *'), 'Atelier Awa');
    await tester.enterText(find.widgetWithText(TextFormField, 'E-mail *'), 'awa@exemple.com');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Choisissez un mot de passe *'), '123');
    await tester.tap(find.text('Créer l\'atelier'));
    await attendre(tester);
    expect(find.text('Au moins 6 caractères'), findsOneWidget);
    expect(atelier.etat, isNull);

    await tester.enterText(
        find.widgetWithText(TextFormField, 'Choisissez un mot de passe *'), 'secret12');
    await tester.tap(find.text('Créer l\'atelier'));
    await attendre(tester);
    expect(atelier.etat?.estAdmin, isTrue);
    expect(atelier.motDePassePatron, 'secret12');

    // Vue du patron : ses téléphones et le bouton d'invitation.
    expect(find.text('Téléphones reliés'), findsOneWidget);
    expect(find.text('Patron (administrateur)'), findsOneWidget);
    await tester.tap(find.text('Inviter un employé'));
    await attendre(tester);
    final code = atelier.codes.keys.single;
    expect(find.text('Code d\'invitation'), findsOneWidget);
    expect(find.text(afficherCode(code)), findsWidgets);
    await tester.tap(find.text('Fermer'));
    await attendre(tester);
    expect(find.text('Codes pas encore utilisés'), findsOneWidget);

    // Annuler le code.
    await tester.tap(find.byTooltip('Annuler ce code'));
    await attendre(tester);
    expect(atelier.codes, isEmpty);
    expect(find.text('Codes pas encore utilisés'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.runAsync(base.close);
  });

  testWidgets('un employé rejoint l\'atelier : son téléphone passe en employé', (tester) async {
    final atelier = FauxAtelier()
      ..codes['ABC234'] = InvitationAtelier(
        code: 'ABC234',
        expire: DateTime.now().add(const Duration(hours: 1)),
      );
    final base = await ouvrirAppli(tester, atelier);
    await allerAtelier(tester);

    await tester.tap(find.text('Rejoindre avec un code'));
    await attendre(tester);
    final champCode = find.widgetWithText(TextFormField, 'Code reçu du patron *');
    await tester.enterText(champCode, 'ab');
    await tester.tap(find.widgetWithText(FilledButton, 'Rejoindre'));
    await attendre(tester);
    expect(find.text('Le code a 6 caractères'), findsOneWidget);

    await tester.enterText(champCode, 'abc 234');
    await tester.enterText(find.widgetWithText(TextFormField, 'Votre nom *'), 'Moussa');
    await tester.tap(find.widgetWithText(FilledButton, 'Rejoindre'));
    await attendre(tester);
    expect(find.text('Rejoindre comme employé ?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Rejoindre').last);
    await attendre(tester);

    expect(atelier.codes, isEmpty); // usage unique
    expect(find.text('Relié comme employé : Moussa'), findsOneWidget);

    // Retour à l'accueil : plus de paramètres, mais l'atelier reste accessible.
    Navigator.of(tester.element(find.text('Relié comme employé : Moussa'))).pop();
    await attendre(tester);
    Navigator.of(tester.element(find.byType(ParametresScreen))).pop();
    await attendre(tester);
    expect(find.byTooltip('Paramètres'), findsNothing);
    expect(find.byTooltip('Atelier en ligne'), findsOneWidget);

    // L'employé peut quitter l'atelier : le téléphone redevient indépendant.
    await tester.tap(find.byTooltip('Atelier en ligne'));
    await attendre(tester);
    await tester.tap(find.text('Quitter l\'atelier'));
    await attendre(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Quitter'));
    await attendre(tester);
    expect(atelier.etat, isNull);
    Navigator.of(tester.element(find.text('Rejoindre avec un code'))).pop();
    await attendre(tester);
    expect(find.byTooltip('Paramètres'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.runAsync(base.close);
  });
}
