import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tail_pro/core/database.dart';
import 'package:tail_pro/models/client.dart';
import 'package:tail_pro/models/mesure.dart';
import 'package:tail_pro/repositories/client_repository.dart';
import 'package:tail_pro/repositories/mesure_repository.dart';
import 'package:tail_pro/repositories/parametres_repository.dart';

void main() {
  sqfliteFfiInit();
  late AppDatabase base;
  late ClientRepository clients;
  late MesureRepository mesures;

  setUp(() async {
    base = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    clients = ClientRepository(base.db);
    mesures = MesureRepository(base.db);
  });
  tearDown(() => base.close());

  Client nouveau(String nom, String prenom, String tel) =>
      Client(nom: nom, prenom: prenom, telephone: tel, creeLe: DateTime(2026, 12, 1));

  test('gabarits par défaut créés (14 champs, jupe masquée pour homme)', () async {
    expect(await mesures.champs('femme'), hasLength(14));
    expect(await mesures.champs('homme'), hasLength(13));
    expect(await mesures.champs('homme', actifsSeulement: false), hasLength(14));
    final p = await ParametresRepository(base.db).lire();
    expect(p.capaciteJour, 5);
    expect(p.joursTravailles, {1, 2, 3, 4, 5, 6});
  });

  test('recherche par nom, prénom ou téléphone', () async {
    await clients.enregistrer(nouveau('OUEDRAOGO', 'Awa', '70 12 34 56'));
    await clients.enregistrer(nouveau('SAWADOGO', 'Issa', '76 98 76 54'));

    expect((await clients.rechercher('')).map((c) => c.nom), ['OUEDRAOGO', 'SAWADOGO']);
    expect((await clients.rechercher('oued')).single.prenom, 'Awa');
    expect((await clients.rechercher('Issa SAWA')).single.nom, 'SAWADOGO');
    expect((await clients.rechercher('7698')).single.nom, 'SAWADOGO');
  });

  test('archivage : le client sort de la liste principale', () async {
    final id = await clients.enregistrer(nouveau('KABORE', 'Paul', ''));
    await clients.archiver(id, true);
    expect(await clients.rechercher(''), isEmpty);
    expect(await clients.rechercher('', archives: true), hasLength(1));
  });

  test('doublon de téléphone détecté malgré le format', () async {
    final id = await clients.enregistrer(nouveau('OUEDRAOGO', 'Awa', '70 12 34 56'));
    expect(await clients.doublonsTelephone('+226 70123456'), hasLength(1));
    expect(await clients.doublonsTelephone('70123456', saufId: id), isEmpty);
    expect(await clients.doublonsTelephone('71123456'), isEmpty);
  });

  test('historique des mesures : la plus récente en premier, anciennes conservées', () async {
    final id = await clients.enregistrer(nouveau('OUEDRAOGO', 'Awa', ''));
    final champs = await mesures.champs('femme');
    await mesures.enregistrerPrise(PriseMesure(
      clientId: id, gabarit: 'femme', date: DateTime(2026, 1, 10),
      valeurs: [ValeurMesure(champId: champs[2].id!, valeur: 90)],
    ));
    await mesures.enregistrerPrise(PriseMesure(
      clientId: id, gabarit: 'femme', date: DateTime(2026, 6, 10),
      valeurs: [ValeurMesure(champId: champs[2].id!, valeur: 94.5)],
    ));
    final h = await mesures.historique(id);
    expect(h, hasLength(2));
    expect(h.first.valeurs.single.valeur, 94.5);
    expect(h.first.valeurs.single.libelle, 'Poitrine');
    expect(h.last.valeurs.single.valeur, 90);
  });

  test('suppression du client : mesures supprimées en cascade', () async {
    final id = await clients.enregistrer(nouveau('OUEDRAOGO', 'Awa', ''));
    final champs = await mesures.champs('femme');
    await mesures.enregistrerPrise(PriseMesure(
      clientId: id, gabarit: 'femme', date: DateTime(2026, 1, 10),
      valeurs: [ValeurMesure(champId: champs.first.id!, valeur: 36)],
    ));
    await clients.supprimer(id);
    expect(await mesures.historique(id), isEmpty);
    expect(await base.db.query('valeurs_mesure'), isEmpty);
  });

  test('plage habituelle : poitrine hors de 40–200 cm signalée', () async {
    final poitrine = (await mesures.champs('femme')).firstWhere((c) => c.libelle == 'Poitrine');
    expect(poitrine.horsPlage(35), isTrue);
    expect(poitrine.horsPlage(95), isFalse);
    expect(poitrine.horsPlage(210), isTrue);
  });
}
