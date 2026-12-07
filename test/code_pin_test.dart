import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tail_pro/core/database.dart';
import 'package:tail_pro/models/utilisateur.dart';
import 'package:tail_pro/repositories/utilisateur_repository.dart';
import 'package:tail_pro/services/code_pin.dart';

void main() {
  group('CodePin', () {
    test('4 à 6 chiffres', () {
      expect(CodePin.valide('1234'), isTrue);
      expect(CodePin.valide('123456'), isTrue);
      expect(CodePin.valide('123'), isFalse);
      expect(CodePin.valide('1234567'), isFalse);
      expect(CodePin.valide('12a4'), isFalse);
    });

    test('empreinte salée : jamais le code en clair, vérifiable', () {
      final a = CodePin.empreinte('1234');
      final b = CodePin.empreinte('1234');
      expect(a, isNot(contains('1234')));
      expect(a, isNot(b)); // sel différent à chaque fois
      expect(CodePin.verifier(a, '1234'), isTrue);
      expect(CodePin.verifier(b, '1234'), isTrue);
      expect(CodePin.verifier(a, '4321'), isFalse);
      expect(CodePin.verifier(null, '1234'), isFalse);
      expect(CodePin.verifier('n\'importe quoi', '1234'), isFalse);
    });

    test('code de secours lisible, saisie tolérante', () {
      final code = CodePin.nouveauCodeSecours();
      expect(code, matches(RegExp(r'^[A-Z2-9]{4}-[A-Z2-9]{4}$')));
      expect(code, isNot(matches(RegExp('[01IOL]'))));
      expect(CodePin.normaliserSecours(' abcd efgh '), 'ABCDEFGH');
      expect(CodePin.normaliserSecours('abcd-efgh'), 'ABCDEFGH');
    });
  });

  group('règles des comptes', () {
    const admin = Utilisateur(id: 1, nom: 'Awa', role: Utilisateur.roleAdmin, pin: 'x');
    const employe = Utilisateur(id: 2, nom: 'Moussa', pin: 'y');

    test('verrouillage actif seulement avec un admin qui a un PIN', () {
      expect(verrouActif([const Utilisateur(id: 1, nom: 'A', role: Utilisateur.roleAdmin)]), isFalse);
      expect(verrouActif([admin, employe]), isTrue);
      expect(verrouActif([employe]), isFalse);
    });

    test('on garde toujours un administrateur avec un PIN', () {
      expect(motifGarderAdmin([admin, employe], employe, moi: 1), isNull);
      expect(motifGarderAdmin([admin, employe], admin, moi: 99), isNotNull);
      expect(motifGarderAdmin([admin, employe], admin, moi: 1), contains('propre compte'));
      const admin2 = Utilisateur(id: 3, nom: 'Issa', role: Utilisateur.roleAdmin, pin: 'z');
      expect(motifGarderAdmin([admin, admin2, employe], admin2, moi: 1), isNull);
    });
  });

  group('UtilisateurRepository', () {
    sqfliteFfiInit();
    late AppDatabase base;
    late UtilisateurRepository repo;

    setUp(() async {
      base = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
      repo = UtilisateurRepository(base.db);
    });
    tearDown(() => base.close());

    test('nouvelle base : un administrateur sans code, appli non verrouillée', () async {
      final liste = await repo.liste();
      expect(liste.single.estAdmin, isTrue);
      expect(liste.single.aUnPin, isFalse);
      expect(verrouActif(liste), isFalse);
    });

    test('PIN, code de secours, employé', () async {
      final adminId = (await repo.liste()).single.id!;
      await repo.definirPin(adminId, '2468');
      final secours = await repo.nouveauSecours(adminId);
      await repo.ajouter(nom: 'Moussa', role: Utilisateur.roleEmploye, pin: '1357');

      final liste = await repo.liste();
      expect(liste.map((u) => u.nom), ['Administrateur', 'Moussa']); // admins d'abord
      final admin = liste.first;
      expect(verrouActif(liste), isTrue);
      expect(admin.pinCorrect('2468'), isTrue);
      expect(admin.pinCorrect('1357'), isFalse);
      expect(admin.secoursCorrect(secours.toLowerCase()), isTrue);
      expect(admin.secoursCorrect('AAAA-AAAA'), isFalse);
      expect(liste.last.pinCorrect('1357'), isTrue);
      // Rien en clair dans la base.
      final brut = (await base.db.query('utilisateurs', where: 'id = ?', whereArgs: [adminId])).single;
      expect(brut['pin'], startsWith('v1\$'));
      expect(brut['secours'], startsWith('v1\$'));
      expect(brut.toString(), isNot(contains(secours.replaceAll('-', ''))));

      // Retirer le PIN efface aussi le code de secours.
      await repo.definirPin(adminId, null);
      final apres = (await repo.liste()).first;
      expect([apres.pin, apres.secours], [null, null]);
    });

    test('un employé n\'a pas de code de secours', () async {
      final id = await repo.ajouter(nom: 'Issa', role: Utilisateur.roleAdmin, pin: '1111');
      await repo.nouveauSecours(id);
      await repo.changerRole(id, Utilisateur.roleEmploye);
      final issa = (await repo.liste()).firstWhere((u) => u.id == id);
      expect(issa.estAdmin, isFalse);
      expect(issa.secours, isNull);
      expect(issa.pinCorrect('1111'), isTrue);
    });
  });
}
