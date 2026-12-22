import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tail_pro/core/database.dart';
import 'package:tail_pro/models/client.dart';
import 'package:tail_pro/models/commande.dart';
import 'package:tail_pro/models/modele.dart';
import 'package:tail_pro/models/paiement.dart';
import 'package:tail_pro/models/rendez_vous.dart';
import 'package:tail_pro/repositories/client_repository.dart';
import 'package:tail_pro/repositories/commande_repository.dart';
import 'package:tail_pro/repositories/modele_repository.dart';
import 'package:tail_pro/repositories/parametres_repository.dart';
import 'package:tail_pro/repositories/rdv_repository.dart';

void main() {
  sqfliteFfiInit();
  late AppDatabase base;
  late CommandeRepository commandes;
  late ModeleRepository modeles;
  late int clientId;

  setUp(() async {
    base = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    commandes = CommandeRepository(base.db);
    modeles = ModeleRepository(base.db);
    clientId = await ClientRepository(base.db).enregistrer(
      Client(nom: 'OUEDRAOGO', prenom: 'Awa', telephone: '70123456', creeLe: DateTime(2026, 12, 1)),
    );
  });
  tearDown(() => base.close());

  Future<int> modele(String nom, {int? delai, int? prix}) => modeles.enregistrer(Modele(
        nom: nom,
        categorie: 'Femme',
        delaiJours: delai,
        prixIndicatif: prix,
        photos: const ['/photos/a.jpg'],
        creeLe: DateTime(2026, 12, 1),
      ));

  Commande commande(DateTime rdv, {List<int> modeleIds = const [], int prix = 0, int avance = 0}) =>
      Commande(
        clientId: clientId,
        dateCommande: DateTime(2026, 12, 3, 10, 30),
        dateRdv: rdv,
        prixTotal: prix,
        avance: avance,
        modeleIds: modeleIds,
      );

  test('modèle : photos et délai relus', () async {
    final id = await modele('Robe sirène', delai: 5, prix: 15000);
    final m = (await modeles.liste()).single;
    expect(m.id, id);
    expect(m.photos, ['/photos/a.jpg']);
    expect(m.delaiJours, 5);
  });

  test('commande : modèles, client et reste à payer relus', () async {
    final robe = await modele('Robe');
    final pagne = await modele('Pagne');
    final id = await commandes.enregistrer(
      commande(DateTime(2026, 12, 10), modeleIds: [robe, pagne], prix: 20000, avance: 5000),
    );
    final c = (await commandes.parId(id))!;
    expect(c.clientNom, 'Awa OUEDRAOGO');
    expect(c.modeleIds.toSet(), {robe, pagne});
    expect(c.modelesNoms, contains('Robe'));
    expect(c.reste, 15000);
    expect(c.dateRdv, DateTime(2026, 12, 10));

    await commandes.encaisser(
        Paiement(commandeId: id, montant: 15000, date: DateTime(2026, 12, 9)));
    expect((await commandes.parId(id))!.solde, isTrue);
  });

  test('paiements : historique, correction, et commande modifiée sans y toucher', () async {
    final id = await commandes.enregistrer(
      commande(DateTime(2026, 12, 10), prix: 20000, avance: 5000),
      moyen: MoyenPaiement.mobileMoney,
      encaissePar: 'Awa',
    );
    final second = await commandes.encaisser(Paiement(
        commandeId: id, montant: 7000, date: DateTime(2026, 12, 9), encaissePar: 'Issa'));
    final liste = await commandes.paiements(id);
    expect(liste.map((p) => (p.montant, p.moyen, p.encaissePar)), [
      (5000, MoyenPaiement.mobileMoney, 'Awa'),
      (7000, MoyenPaiement.especes, 'Issa'),
    ]);
    expect(liste.first.date, DateTime(2026, 12, 3, 10, 30));

    await commandes.enregistrer((await commandes.parId(id))!); // simple modification
    expect((await commandes.parId(id))!.avance, 12000);

    await commandes.supprimerPaiement(second);
    expect((await commandes.parId(id))!.reste, 15000);

    await commandes.supprimer(id);
    expect(await base.db.query('paiements'), isEmpty);
    final traces = await base.db.query('suppressions', where: "table_nom = 'paiements'");
    expect(traces, hasLength(2));
  });

  test('migration v12 → v13 : le total déjà versé devient un paiement', () async {
    final chemin = '${await databaseFactoryFfi.getDatabasesPath()}/migration_v13_test.db';
    await databaseFactoryFfi.deleteDatabase(chemin);
    final v12 = await databaseFactoryFfi.openDatabase(chemin,
        options: OpenDatabaseOptions(
          version: 12,
          onCreate: (db, _) async {
            await db.execute('CREATE TABLE suppressions (id INTEGER PRIMARY KEY, '
                'table_nom TEXT, uid TEXT, le INTEGER)');
            await db.execute('CREATE TABLE commandes (id INTEGER PRIMARY KEY, uid TEXT, '
                'maj INTEGER NOT NULL DEFAULT 0, envoye INTEGER NOT NULL DEFAULT 0, '
                'date_commande TEXT NOT NULL, avance INTEGER NOT NULL DEFAULT 0)');
            await db.insert('commandes',
                {'id': 1, 'uid': 'abc', 'date_commande': '2026-12-01T00:00:00.000', 'avance': 5000});
            await db.insert('commandes',
                {'id': 2, 'uid': 'def', 'date_commande': '2026-12-02T00:00:00.000'});
          },
        ));
    await v12.close();

    final v13 = await AppDatabase.open(factory: databaseFactoryFfi, path: chemin);
    final p = (await v13.db.query('paiements')).single; // rien pour la commande sans avance
    expect([p['commande_id'], p['montant'], p['moyen'], p['uid'], p['envoye']],
        [1, 5000, 'reprise', 'reprise-abc', 0]);
    expect(p['maj'] as int, greaterThan(0));
    // Les paiements suivants sont suivis, et le cumul de la commande suit.
    await v13.db.insert('paiements', {'commande_id': 2, 'montant': 100, 'date': '2026-12-03'});
    expect((await v13.db.query('paiements', where: 'commande_id = 2')).single['uid'], isNotNull);
    final cmd = await v13.db.query('commandes', orderBy: 'id');
    expect(cmd.map((c) => c['avance']), [5000, 100]);
    await v13.close();
    await databaseFactoryFfi.deleteDatabase(chemin);
  });

  test('base passée par la première version des paiements (« v9 ») : réparée en v13', () async {
    final chemin = '${await databaseFactoryFfi.getDatabasesPath()}/migration_v9p_test.db';
    await databaseFactoryFfi.deleteDatabase(chemin);
    // Installation neuve de cette version : paiements, mais ni `avance` ni thèmes.
    final v9 = await databaseFactoryFfi.openDatabase(chemin,
        options: OpenDatabaseOptions(
          version: 9,
          onCreate: (db, _) async {
            await db.execute('CREATE TABLE parametres (id INTEGER PRIMARY KEY)');
            await db.insert('parametres', {'id': 1});
            await db.execute('CREATE TABLE prises_mesure (id INTEGER PRIMARY KEY)');
            await db.execute('CREATE TABLE commandes (id INTEGER PRIMARY KEY, uid TEXT, '
                'maj INTEGER NOT NULL DEFAULT 0, envoye INTEGER NOT NULL DEFAULT 0, '
                'date_commande TEXT NOT NULL)');
            await db.insert('commandes', {'id': 1, 'uid': 'abc', 'date_commande': '2026-12-01'});
            await db.execute('CREATE TABLE paiements (id INTEGER PRIMARY KEY, commande_id INTEGER, '
                "montant INTEGER, date TEXT, moyen TEXT NOT NULL DEFAULT 'especes', "
                "encaisse_par TEXT NOT NULL DEFAULT '', uid TEXT, maj INTEGER, envoye INTEGER)");
            await db.insert('paiements',
                {'commande_id': 1, 'montant': 3000, 'date': '2026-12-02', 'uid': 'p1', 'maj': 1});
          },
        ));
    await v9.close();

    final v13 = await AppDatabase.open(factory: databaseFactoryFfi, path: chemin);
    final params = (await v13.db.query('parametres')).single;
    expect([params['theme_id'], params['motif_id']], ['daylight_light', 'faso_diamonds']);
    expect((await v13.db.query('commandes')).single['avance'], 3000);
    expect(await v13.db.query('paiements'), hasLength(1)); // aucun paiement en double
    await v13.close();
    await databaseFactoryFfi.deleteDatabase(chemin);
  });

  test('commande avec photos du modèle, sans modèle du catalogue', () async {
    final id = await commandes.enregistrer(Commande(
      clientId: clientId,
      dateCommande: DateTime(2026, 12, 3),
      dateRdv: DateTime(2026, 12, 10),
      photosModele: const ['/photos/face.jpg', '/photos/dos.jpg'],
    ));
    final c = (await commandes.parId(id))!;
    expect(c.photosModele, ['/photos/face.jpg', '/photos/dos.jpg']);
    expect(c.modeleIds, isEmpty);
  });

  test('ajout au catalogue : modèle rattaché sans toucher au reste de la commande', () async {
    final id = await commandes.enregistrer(Commande(
      clientId: clientId,
      dateCommande: DateTime(2026, 12, 3),
      dateRdv: DateTime(2026, 12, 10),
      dateRdvManuelle: true,
      prixTotal: 12000,
      photosModele: const ['/photos/face.jpg'],
    ));
    final robe = await modele('Robe portefeuille');
    await commandes.lierModele(id, robe);
    await commandes.lierModele(id, robe); // deuxième appel sans effet ni erreur
    final c = (await commandes.parId(id))!;
    expect(c.modeleIds, [robe]);
    expect(c.modelesNoms, 'Robe portefeuille');
    expect(c.dateRdv, DateTime(2026, 12, 10));
    expect(c.dateRdvManuelle, isTrue);
    expect(c.prixTotal, 12000);
    expect(c.photosModele, ['/photos/face.jpg']);
  });

  test('modèle déjà au catalogue : retrouvé par son nom, casse ignorée', () async {
    final robe = await modele('Robe sirène');
    expect((await modeles.parNom('  robe   SIRÈNE '))?.id, robe);
    expect(await modeles.parNom('Boubou'), isNull);
    await modeles.archiver(robe, true);
    expect((await modeles.parNom('Robe sirène'))?.actif, isFalse);
  });

  test('plusieurs tissus par commande, relus dans l\'ordre', () async {
    final id = await commandes.enregistrer(Commande(
      clientId: clientId,
      dateCommande: DateTime(2026, 12, 3),
      dateRdv: DateTime(2026, 12, 10),
      photosModele: const ['/photos/modele.jpg'],
      tissus: const [
        Tissu(photo: '/photos/wax.jpg', description: 'Wax bleu, 3 m'),
        Tissu(source: 'atelier', description: 'Doublure'),
        Tissu(),
      ],
    ));
    final c = (await commandes.parId(id))!;
    expect(c.tissus, hasLength(3));
    expect(c.tissus[0].photo, '/photos/wax.jpg');
    expect(c.tissus[0].description, 'Wax bleu, 3 m');
    expect(c.tissus[0].fourniParAtelier, isFalse);
    expect(c.tissus[1].fourniParAtelier, isTrue);
    expect(c.tissus[1].photo, isNull);
    expect(c.tissus[2].description, isEmpty);
    expect(c.toutesLesPhotos, ['/photos/modele.jpg', '/photos/wax.jpg']);
  });

  test('migration v3 → v4 : le tissu déjà saisi devient le premier de la liste', () async {
    final chemin = '${await databaseFactoryFfi.getDatabasesPath()}/migration_v4_test.db';
    await databaseFactoryFfi.deleteDatabase(chemin);
    final v3 = await databaseFactoryFfi.openDatabase(chemin,
        options: OpenDatabaseOptions(
          version: 3,
          onCreate: (db, _) async {
            await db.execute('CREATE TABLE commandes (id INTEGER PRIMARY KEY, '
                "statut TEXT NOT NULL DEFAULT 'enregistree', "
                "tissu_source TEXT NOT NULL DEFAULT 'client', tissu_photo TEXT)");
            await db.insert('commandes', {'id': 1, 'tissu_source': 'client', 'tissu_photo': '/p/t.jpg'});
            await db.insert('commandes', {'id': 2, 'tissu_source': 'atelier'});
            await db.execute('CREATE TABLE parametres (id INTEGER PRIMARY KEY)');
            await db.execute('CREATE TABLE prises_mesure (id INTEGER PRIMARY KEY)');
          },
        ));
    await v3.close();

    final v4 = await AppDatabase.open(factory: databaseFactoryFfi, path: chemin);
    final rows = await v4.db.query('commandes', orderBy: 'id');
    final t1 = Tissu.listeDepuisJson(rows[0]['tissus'] as String);
    final t2 = Tissu.listeDepuisJson(rows[1]['tissus'] as String);
    expect(t1.single.photo, '/p/t.jpg');
    expect(t1.single.fourniParAtelier, isFalse);
    expect(t2.single.photo, isNull);
    expect(t2.single.fourniParAtelier, isTrue);
    await v4.close();
    await databaseFactoryFfi.deleteDatabase(chemin);
  });

  test('modification : les modèles sont remplacés', () async {
    final robe = await modele('Robe');
    final pagne = await modele('Pagne');
    final id = await commandes.enregistrer(commande(DateTime(2026, 12, 10), modeleIds: [robe]));
    final c = (await commandes.parId(id))!;
    await commandes.enregistrer(Commande(
      id: id, clientId: clientId, dateCommande: c.dateCommande, dateRdv: c.dateRdv,
      modeleIds: [pagne],
    ));
    expect((await commandes.parId(id))!.modeleIds, [pagne]);
  });

  test('filtres et retards', () async {
    final a = await commandes.enregistrer(commande(DateTime(2026, 12, 1)));
    final b = await commandes.enregistrer(commande(DateTime(2026, 12, 10)));
    await commandes.changerStatut(b, StatutCommande.prete);
    final couture = await commandes.enregistrer(commande(DateTime(2026, 12, 8)));
    await commandes.changerStatut(couture, StatutCommande.enCours);
    final annulee = await commandes.enregistrer(commande(DateTime(2026, 12, 2)));
    await commandes.changerStatut(annulee, StatutCommande.annulee);

    // « En cours » : tout ce qui n'est pas encore livré ni annulé, par date de livraison.
    expect((await commandes.liste(FiltreCommandes.enCours)).map((c) => c.id), [a, couture, b]);
    expect((await commandes.liste(FiltreCommandes.pretes)).map((c) => c.id), [b]);
    expect((await commandes.enRetard(DateTime(2026, 12, 5))).map((c) => c.id), [a]);

    await commandes.changerStatut(a, StatutCommande.livree);
    expect(await commandes.enRetard(DateTime(2026, 12, 5)), isEmpty);
  });

  test('charge de l\'atelier : la commande modifiée n\'est pas comptée', () async {
    final params = ParametresRepository(base.db);
    final id = await commandes.enregistrer(commande(DateTime(2026, 12, 10)));
    await commandes.enregistrer(commande(DateTime(2026, 12, 10)));
    expect((await params.livraisonsParJour(DateTime(2026, 12, 1)))[DateTime(2026, 12, 10)], 2);
    expect(
      (await params.livraisonsParJour(DateTime(2026, 12, 1), saufCommandeId: id))[DateTime(2026, 12, 10)],
      1,
    );
  });

  test('modèle déjà commandé : archivé au lieu d\'être supprimé', () async {
    final robe = await modele('Robe');
    final libre = await modele('Libre');
    await commandes.enregistrer(commande(DateTime(2026, 12, 10), modeleIds: [robe]));

    expect(await modeles.supprimer(robe), isFalse);
    expect(await modeles.supprimer(libre), isTrue);
    expect(await modeles.liste(), isEmpty);
    expect((await modeles.liste(archives: true)).single.nom, 'Robe');
  });

  test('rendez-vous : lus par période avec le nom du client', () async {
    final rdv = RdvRepository(base.db);
    await rdv.enregistrer(RendezVous(
        clientId: clientId, type: 'essayage', dateHeure: DateTime(2026, 12, 8, 10)));
    final annule = await rdv.enregistrer(RendezVous(
        clientId: clientId, type: 'mesure', dateHeure: DateTime(2026, 12, 8, 15)));
    await rdv.changerStatut(annule, 'annule');

    final liste = await rdv.entre(DateTime(2026, 12, 8), DateTime(2026, 12, 9));
    expect(liste.single.libelleType, 'Essayage');
    expect(liste.single.clientNom, 'Awa OUEDRAOGO');
  });

  test('migration v1 → v13 : colonnes ajoutées, données conservées', () async {
    final chemin = '${await databaseFactoryFfi.getDatabasesPath()}/migration_test.db';
    await databaseFactoryFfi.deleteDatabase(chemin);
    // Base v1 minimale (tables touchées par la migration).
    final v1 = await databaseFactoryFfi.openDatabase(chemin,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) async {
            await db.execute('CREATE TABLE clients (id INTEGER PRIMARY KEY)');
            await db.execute('CREATE TABLE commandes (id INTEGER PRIMARY KEY, client_id INTEGER, '
                "statut TEXT NOT NULL DEFAULT 'enregistree')");
            await db.execute('CREATE TABLE rendez_vous (id INTEGER PRIMARY KEY)');
            await db.execute('CREATE TABLE modeles (id INTEGER PRIMARY KEY, nom TEXT)');
            await db.execute('CREATE TABLE prises_mesure (id INTEGER PRIMARY KEY)');
            await db.insert('modeles', {'nom': 'Boubou'});
            await db.insert('commandes', {'id': 1, 'client_id': 1, 'statut': 'enregistree'});
            await db.insert('commandes', {'id': 2, 'client_id': 1, 'statut': 'prete'});
            await db.execute("CREATE TABLE parametres (id INTEGER PRIMARY KEY, nom_atelier TEXT)");
            await db.insert('parametres', {'id': 1, 'nom_atelier': 'Atelier Awa'});
          },
        ));
    await v1.close();

    final v2 = await AppDatabase.open(factory: databaseFactoryFfi, path: chemin);
    final m = (await v2.db.query('modeles')).single;
    expect(m['nom'], 'Boubou');
    expect(m['actif'], 1);
    // v5 : « Enregistrée » devient « En couture », les autres statuts ne bougent pas.
    final statuts = await v2.db.query('commandes', columns: ['statut'], orderBy: 'id');
    expect(statuts.map((r) => r['statut']), ['en_cours', 'prete']);
    final cmd = (await v2.db.query('commandes', where: 'id = 1')).single;
    expect(cmd['note'], '');
    expect(cmd['photos_modele'], '[]');
    expect(cmd['tissus'], '[]');
    // v6 : rappels activés par défaut, réglages de l'atelier conservés.
    final p = (await v2.db.query('parametres')).single;
    expect(p['nom_atelier'], 'Atelier Awa');
    expect([p['notif_actives'], p['notif_heure'], p['notif_rdv_minutes']], [1, 450, 60]);
    // v7 : un administrateur sans code PIN (l'appli s'ouvre comme avant), verrou à 5 min.
    expect(p['verrou_minutes'], 5);
    final u = (await v2.db.query('utilisateurs')).single;
    expect([u['role'], u['pin'], u['secours']], ['admin', null, null]);
    // v8 : chaque fiche existante reçoit son identifiant commun et part « à envoyer ».
    final suivis = await v2.db.query('commandes', columns: ['uid', 'maj', 'envoye']);
    expect(suivis.map((r) => r['uid']).toSet(), hasLength(2));
    expect(suivis.every((r) => r['uid'] != null && (r['maj'] as int) > 0 && r['envoye'] == 0),
        isTrue);
    expect(await v2.db.query('suppressions'), isEmpty);
    // v9 (thèmes) et v13 (paiements) : réglages par défaut, aucun paiement inventé.
    expect([p['theme_id'], p['motif_id']], ['daylight_light', 'faso_diamonds']);
    expect(await v2.db.query('paiements'), isEmpty);
    await v2.close();
    await databaseFactoryFfi.deleteDatabase(chemin);
  });
}
