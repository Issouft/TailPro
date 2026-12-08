import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tail_pro/core/database.dart';
import 'package:tail_pro/models/client.dart';
import 'package:tail_pro/models/commande.dart';
import 'package:tail_pro/models/modele.dart';
import 'package:tail_pro/repositories/client_repository.dart';
import 'package:tail_pro/repositories/commande_repository.dart';
import 'package:tail_pro/repositories/modele_repository.dart';

/// v8 : suivi des modifications (uid, maj, envoye, suppressions) fait par SQLite.
void main() {
  sqfliteFfiInit();
  late AppDatabase base;
  late Database db;
  late ClientRepository clients;

  setUp(() async {
    base = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    db = base.db;
    clients = ClientRepository(db);
  });
  tearDown(() => base.close());

  Future<Map<String, Object?>> ligne(String table, int id) async =>
      (await db.query(table, where: 'id = ?', whereArgs: [id])).single;

  /// Ce que fera la synchronisation après l'envoi : la fiche est à jour en ligne.
  Future<void> marquerEnvoye(String table, int id) =>
      db.update(table, {'envoye': 1}, where: 'id = ?', whereArgs: [id]);

  Future<int> nouveauClient([String nom = 'OUEDRAOGO']) =>
      clients.enregistrer(Client(nom: nom, creeLe: DateTime(2026, 12, 7)));

  test('une nouvelle fiche reçoit un uid unique et part « à envoyer »', () async {
    final a = await ligne('clients', await nouveauClient());
    final b = await ligne('clients', await nouveauClient('KABORE'));
    expect(a['uid'], matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(a['uid'], isNot(b['uid']));
    expect(a['maj'] as int, greaterThan(0));
    expect(a['envoye'], 0);
  });

  test('une modification locale remet la fiche « à envoyer »', () async {
    final id = await nouveauClient();
    await marquerEnvoye('clients', id);
    final avant = await ligne('clients', id);
    expect(avant['envoye'], 1);

    await clients.archiver(id, true);
    final apres = await ligne('clients', id);
    expect(apres['envoye'], 0);
    expect(apres['uid'], avant['uid']);
    expect(apres['maj'] as int, greaterThanOrEqualTo(avant['maj'] as int));
  });

  test('une fiche reçue (maj et envoye fournis) n\'est pas renvoyée', () async {
    final id = await nouveauClient();
    await db.update('clients', {'nom': 'SAWADOGO', 'maj': 1234, 'envoye': 1},
        where: 'id = ?', whereArgs: [id]);
    final c = await ligne('clients', id);
    expect([c['nom'], c['maj'], c['envoye']], ['SAWADOGO', 1234, 1]);

    await db.insert('clients', {
      'nom': 'ZONGO', 'cree_le': '2026-12-07', 'uid': 'venu-d-ailleurs', 'maj': 99, 'envoye': 1,
    });
    final recu = (await db.query('clients', where: "uid = 'venu-d-ailleurs'")).single;
    expect([recu['maj'], recu['envoye']], [99, 1]);
  });

  test('les suppressions sont notées, y compris en cascade', () async {
    final id = await nouveauClient();
    final commandes = CommandeRepository(db);
    final cmd = await commandes.enregistrer(Commande(
      clientId: id, dateCommande: DateTime(2026, 12, 7), dateRdv: DateTime(2026, 12, 14),
    ));
    final uidClient = (await ligne('clients', id))['uid'];
    final uidCommande = (await ligne('commandes', cmd))['uid'];

    await clients.supprimer(id);
    final traces = await db.query('suppressions', orderBy: 'id');
    expect(
      traces.map((t) => (t['table_nom'], t['uid'], t['envoye'])),
      containsAll([('clients', uidClient, 0), ('commandes', uidCommande, 0)]),
    );
  });

  test('lier un modèle à une commande la remet « à envoyer »', () async {
    final id = await nouveauClient();
    final commandes = CommandeRepository(db);
    final cmd = await commandes.enregistrer(Commande(
      clientId: id, dateCommande: DateTime(2026, 12, 7), dateRdv: DateTime(2026, 12, 14),
    ));
    final robe = await ModeleRepository(db).enregistrer(
        Modele(nom: 'Robe', categorie: 'Femme', creeLe: DateTime(2026, 12, 7)));
    await marquerEnvoye('commandes', cmd);

    await commandes.lierModele(cmd, robe);
    expect((await ligne('commandes', cmd))['envoye'], 0);
  });

  test('les champs de mesure d\'origine ont le même uid sur tous les téléphones', () async {
    final champs = await db.query('champs_mesure', orderBy: 'id');
    expect(champs, hasLength(AppDatabase.nombreChampsParDefaut));
    expect(champs.first['uid'], 'champ-defaut-1');
    expect(champs.last['uid'], 'champ-defaut-${AppDatabase.nombreChampsParDefaut}');
  });
}
