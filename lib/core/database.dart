import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Base SQLite locale : toutes les données de l'atelier vivent ici (hors ligne d'abord).
class AppDatabase {
  AppDatabase._(this.db);

  final Database db;

  /// v2 : note sur commandes et rendez-vous, modèles archivables.
  /// v3 : photos du modèle demandé, propres à chaque commande.
  /// v4 : plusieurs tissus par commande (colonne JSON `tissus`). Les anciennes
  ///      colonnes tissu_source / tissu_photo restent dans les bases mises à jour
  ///      (Android 8 ne sait pas supprimer une colonne) mais ne sont plus lues.
  /// v5 : l'étape « Enregistrée » est fusionnée avec « En couture ».
  /// v6 : réglages des notifications dans `parametres`.
  /// v7 : code PIN — code de secours des administrateurs (`utilisateurs.secours`)
  ///      et délai avant verrouillage (`parametres.verrou_minutes`).
  /// v8 : préparation de la synchronisation en ligne — identifiant unique (`uid`),
  ///      date de modification (`maj`), indicateur `envoye` et table `suppressions`.
  /// v9 : apparence multi-thèmes et motifs d'arrière-plan (`theme_id`, `motif_id`).
  /// v10 : type d'élément sur les prises de mesures (`type_vetement`) et activation
  ///       du déverrouillage biométrique (`parametres.biometrie_active`).
  /// v11 : état de synchronisation cloud (`etat_synchro`) et suivi des photos (`photos_sync`).
  /// v12 : indicateur d'affichage du carrousel de bienvenue (`etat_synchro.bienvenue_vue`).
  /// v13 : historique des paiements (table `paiements`). `commandes.avance` reste le
  ///       total versé, recalculé par SQLite à chaque paiement (voir [_cumulPaiements]).
  ///       Cette étape répare aussi une base passée par une première version des
  ///       paiements, numérotée v9 avant la fusion avec les thèmes.
  static const int version = 13;

  /// Tables partagées entre les téléphones de l'atelier. Les tables de liaison
  /// (`valeurs_mesure`, `commande_modeles`) voyagent avec leur fiche parente.
  static const tablesSynchronisees = [
    'clients',
    'champs_mesure',
    'prises_mesure',
    'modeles',
    'commandes',
    'paiements',
    'rendez_vous',
    'periodes_forte_demande',
  ];

  /// Tables de liaison : une modification marque la fiche parente comme à envoyer.
  static const _liaisons = {
    'valeurs_mesure': ('prises_mesure', 'prise_id'),
    'commande_modeles': ('commandes', 'commande_id'),
  };

  /// Nombre de champs de mesure créés à l'installation (3 gabarits).
  static int get nombreChampsParDefaut => 3 * champsParDefaut.length;

  /// Heure actuelle en millisecondes (UTC), calculée par SQLite.
  static const _maintenant = "CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)";

  /// Ouvre la base. [factory] et [path] servent aux tests (base en mémoire).
  static Future<AppDatabase> open({DatabaseFactory? factory, String? path}) async {
    final f = factory ?? databaseFactory;
    final dbPath = path ?? await cheminParDefaut(f);
    final db = await f.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: version,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, _) async {
          await _createSchema(db);
          await _seed(db);
          await _preparerSynchro(db);
          await _cumulPaiements(db);
        },
        onUpgrade: (db, ancienne, _) async {
          if (ancienne < 2) {
            await db.execute("ALTER TABLE commandes ADD COLUMN note TEXT NOT NULL DEFAULT ''");
            await db.execute("ALTER TABLE rendez_vous ADD COLUMN note TEXT NOT NULL DEFAULT ''");
            await db.execute('ALTER TABLE modeles ADD COLUMN actif INTEGER NOT NULL DEFAULT 1');
            await db.execute('CREATE INDEX idx_commandes_client ON commandes(client_id)');
          }
          if (ancienne < 3) {
            await db.execute(
                "ALTER TABLE commandes ADD COLUMN photos_modele TEXT NOT NULL DEFAULT '[]'");
          }
          if (ancienne < 4) {
            await db.execute("ALTER TABLE commandes ADD COLUMN tissus TEXT NOT NULL DEFAULT '[]'");
            await _reprendreTissus(db);
          }
          if (ancienne < 5) {
            await db.execute(
                "UPDATE commandes SET statut = 'en_cours' WHERE statut = 'enregistree'");
          }
          if (ancienne < 6) {
            for (final colonne in _colonnesNotifications) {
              await db.execute('ALTER TABLE parametres ADD COLUMN $colonne');
            }
          }
          if (ancienne < 7) {
            await db.execute('ALTER TABLE parametres ADD COLUMN $_colonneVerrou');
            if (!await _tableExiste(db, 'utilisateurs')) {
              await db.execute(_tableUtilisateurs);
            } else {
              await db.execute('ALTER TABLE utilisateurs ADD COLUMN secours TEXT');
            }
            // Il faut toujours un administrateur (il ouvre l'appli tant qu'il n'a pas de PIN).
            final admins = await db.query('utilisateurs', where: "role = 'admin'");
            if (admins.isEmpty) {
              await db.insert('utilisateurs', {'nom': 'Administrateur', 'role': 'admin'});
            }
          }
          if (ancienne < 8) {
            await _preparerSynchro(db);
          }
          if (ancienne < 9) {
            for (final colonne in _colonnesApparence) {
              await db.execute('ALTER TABLE parametres ADD COLUMN $colonne');
            }
          }
          if (ancienne < 10) {
            await db.execute(
                "ALTER TABLE prises_mesure ADD COLUMN type_vetement TEXT NOT NULL DEFAULT 'ensemble'");
            await db.execute('ALTER TABLE parametres ADD COLUMN $_colonneBiometrie');
          }
          if (ancienne < 11) {
            await _creerTablesSynchroCloud(db);
          }
          if (ancienne < 12) {
            final cols = (await db.rawQuery('PRAGMA table_info(etat_synchro)'))
                .map((c) => c['name'] as String)
                .toSet();
            if (!cols.contains('bienvenue_vue')) {
              await db.execute(
                'ALTER TABLE etat_synchro ADD COLUMN bienvenue_vue INTEGER NOT NULL DEFAULT 1',
              );
            }
          }
          if (ancienne < 13) {
            await _installerPaiements(db);
          }
        },
      ),
    );
    return AppDatabase._(db);
  }

  Future<void> close() => db.close();

  /// Vide les données métier locales (avant de rejoindre un atelier ou après révocation)
  /// tout en conservant les préférences locales d'apparence et de notifications.
  Future<void> viderDonneesAtelier() async {
    await db.transaction((txn) async {
      await txn.execute('DELETE FROM rendez_vous');
      await txn.execute('DELETE FROM commande_modeles');
      await txn.execute('DELETE FROM paiements');
      await txn.execute('DELETE FROM commandes');
      await txn.execute('DELETE FROM valeurs_mesure');
      await txn.execute('DELETE FROM prises_mesure');
      await txn.execute('DELETE FROM modeles');
      await txn.execute('DELETE FROM clients');
      await txn.execute('DELETE FROM champs_mesure');
      await txn.execute('DELETE FROM periodes_forte_demande');
      await txn.execute('DELETE FROM suppressions');
      await txn.execute('DELETE FROM photos_sync');
      await txn.update(
        'etat_synchro',
        {'derniere_synchro_ms': 0},
        where: 'id = 1',
      );
    });
  }

  /// Indique si la base contient déjà des données métier (clients, commandes ou modèles).
  Future<bool> aDesDonneesMetier() async {
    for (final t in ['clients', 'commandes', 'modeles']) {
      final res = await db.rawQuery('SELECT COUNT(*) AS n FROM $t');
      if ((Sqflite.firstIntValue(res) ?? 0) > 0) return true;
    }
    return false;
  }

  /// Fichier de la base sur le téléphone.
  static Future<String> cheminParDefaut([DatabaseFactory? factory]) async =>
      p.join(await (factory ?? databaseFactory).getDatabasesPath(), 'tail_pro.db');

  /// v6 : réglages des rappels (mêmes définitions à la création et à la mise à jour).
  static const _colonnesNotifications = [
    'notif_actives INTEGER NOT NULL DEFAULT 1',
    'notif_heure INTEGER NOT NULL DEFAULT 450',
    'notif_rdv_minutes INTEGER NOT NULL DEFAULT 60',
  ];

  /// v7 : minutes passées hors de l'appli avant de redemander le code PIN.
  static const _colonneVerrou = 'verrou_minutes INTEGER NOT NULL DEFAULT 5';

  /// v9 : thème visuel et motif d'arrière-plan (alignés sur MobM).
  static const _colonnesApparence = [
    "theme_id TEXT NOT NULL DEFAULT 'daylight_light'",
    "motif_id TEXT NOT NULL DEFAULT 'faso_diamonds'",
  ];

  /// v10 : déverrouillage biométrique (empreinte / visage) si l'appareil le supporte.
  static const _colonneBiometrie = 'biometrie_active INTEGER NOT NULL DEFAULT 1';

  /// `pin` et `secours` : empreintes (jamais le code en clair), voir services/code_pin.dart.
  static const _tableUtilisateurs = '''
      CREATE TABLE utilisateurs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        nom TEXT NOT NULL,
        role TEXT NOT NULL,
        pin TEXT,
        secours TEXT
      )''';

  /// v11 : état local de la connexion à l'atelier cloud et suivi des photos.
  static Future<void> _creerTablesSynchroCloud(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS etat_synchro (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        atelier_id TEXT,
        atelier_nom TEXT NOT NULL DEFAULT '',
        user_uid TEXT,
        user_email TEXT NOT NULL DEFAULT '',
        user_nom TEXT NOT NULL DEFAULT '',
        role_preset TEXT NOT NULL DEFAULT 'chef_atelier',
        permissions_json TEXT NOT NULL DEFAULT '',
        est_proprietaire INTEGER NOT NULL DEFAULT 0,
        derniere_synchro_ms INTEGER NOT NULL DEFAULT 0,
        bienvenue_vue INTEGER NOT NULL DEFAULT 0
      )''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS photos_sync (
        chemin_local TEXT PRIMARY KEY,
        storage_path TEXT,
        etat TEXT NOT NULL DEFAULT 'en_attente_envoi',
        maj INTEGER NOT NULL DEFAULT 0
      )''');
    await db.insert(
      'etat_synchro',
      {'id': 1},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  /// v13 : un versement par ligne ; le total versé d'une commande en est la somme.
  static const _tablePaiements = '''
      CREATE TABLE paiements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        commande_id INTEGER NOT NULL REFERENCES commandes(id) ON DELETE CASCADE,
        montant INTEGER NOT NULL,
        date TEXT NOT NULL,
        moyen TEXT NOT NULL DEFAULT 'especes',
        encaisse_par TEXT NOT NULL DEFAULT ''
      )''';
  static const _indexPaiements =
      'CREATE INDEX IF NOT EXISTS idx_paiements_commande ON paiements(commande_id, date)';

  static Future<Set<String>> _colonnes(Database db, String table) async =>
      (await db.rawQuery('PRAGMA table_info($table)')).map((c) => c['name'] as String).toSet();

  /// v13 : installe les paiements, quelle que soit la base de départ :
  /// - v12 (thèmes, synchro) : la table est créée, l'ancien total devient un paiement ;
  /// - « v9 paiements » (première version, avant la fusion) : la table existe déjà,
  ///   mais les colonnes des thèmes (v9 de l'autre branche) et `avance` peuvent manquer.
  static Future<void> _installerPaiements(Database db) async {
    if (await _tableExiste(db, 'parametres')) {
      final cols = await _colonnes(db, 'parametres');
      for (final colonne in _colonnesApparence) {
        if (!cols.contains(colonne.split(' ').first)) {
          await db.execute('ALTER TABLE parametres ADD COLUMN $colonne');
        }
      }
    }
    if (!await _tableExiste(db, 'commandes')) return;
    if (!(await _colonnes(db, 'commandes')).contains('avance')) {
      await db.execute('ALTER TABLE commandes ADD COLUMN avance INTEGER NOT NULL DEFAULT 0');
    }
    final suivi = (await _colonnes(db, 'commandes')).contains('uid');
    if (!await _tableExiste(db, 'paiements')) {
      await db.execute(_tablePaiements);
      if (suivi) await _ajouterColonnesSuivi(db, 'paiements');
      await _reprendreAvances(db);
      if (suivi) await _suivreModifications(db, 'paiements');
    }
    await db.execute(_indexPaiements);
    // Base « v9 paiements » neuve : `avance` vient d'être ajoutée à 0, on la recalcule.
    await db.execute('''
      UPDATE commandes SET avance =
        (SELECT COALESCE(SUM(p.montant), 0) FROM paiements p WHERE p.commande_id = commandes.id)
      WHERE avance IS NOT
        (SELECT COALESCE(SUM(p.montant), 0) FROM paiements p WHERE p.commande_id = commandes.id)''');
    await _cumulPaiements(db);
  }

  /// `commandes.avance` suit la somme des paiements : la synchronisation, les
  /// finances et les documents PDF continuent de lire cette colonne. La commande
  /// n'est modifiée (donc remise « à envoyer ») que si le total change vraiment.
  static Future<void> _cumulPaiements(Database db) async {
    for (final (evenement, ligne) in [('INSERT', 'NEW'), ('UPDATE', 'NEW'), ('DELETE', 'OLD')]) {
      final total = '(SELECT COALESCE(SUM(montant), 0) FROM paiements '
          'WHERE commande_id = $ligne.commande_id)';
      await db.execute('''
        CREATE TRIGGER IF NOT EXISTS cumul_paiements_${evenement.toLowerCase()}
        AFTER $evenement ON paiements
        BEGIN
          UPDATE commandes SET avance = $total
          WHERE id = $ligne.commande_id AND avance IS NOT $total;
        END''');
    }
  }

  /// Le total déjà versé de chaque commande devient son premier paiement.
  /// Son uid est tiré de celui de la commande : deux téléphones partis de la même
  /// base auront le même paiement, et non deux à additionner.
  static Future<void> _reprendreAvances(Database db) async {
    final cols = await _colonnes(db, 'commandes');
    if (!cols.containsAll(['avance', 'date_commande'])) return;
    final suivi = cols.contains('uid');
    await db.execute('''
      INSERT INTO paiements (commande_id, montant, date, moyen${suivi ? ', uid, maj' : ''})
      SELECT id, avance, date_commande, 'reprise'${suivi ? ", 'reprise-' || uid, $_maintenant" : ''}
      FROM commandes WHERE avance <> 0''');
  }

  static Future<bool> _tableExiste(Database db, String nom) async => (await db.query(
        'sqlite_master',
        where: "type = 'table' AND name = ?",
        whereArgs: [nom],
      ))
          .isNotEmpty;

  /// v8 : suivi des modifications pour la synchronisation, entièrement fait par
  /// SQLite (déclencheurs) : les repositories et les écrans n'ont rien à changer.
  ///
  /// - `uid` : identifiant commun à tous les téléphones (l'`id` reste local) ;
  /// - `maj` : date de dernière modification, en millisecondes ;
  /// - `envoye` : 0 tant que la modification n'est pas partie en ligne ;
  /// - `suppressions` : trace des fiches supprimées, à transmettre aux autres.
  ///
  /// La synchronisation écrira les fiches reçues avec leur propre `maj` et
  /// `envoye = 1` : les déclencheurs ne les marqueront donc pas à renvoyer.
  static Future<void> _preparerSynchro(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS suppressions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        table_nom TEXT NOT NULL,
        uid TEXT NOT NULL,
        le INTEGER NOT NULL,
        envoye INTEGER NOT NULL DEFAULT 0
      )''');

    // Une vraie base a toutes ces tables ; on ignore celles qui manqueraient.
    final tables = [
      for (final t in tablesSynchronisees)
        if (await _tableExiste(db, t)) t,
    ];

    for (final t in tables) {
      await _ajouterColonnesSuivi(db, t);
      await db.execute(
          'UPDATE $t SET uid = lower(hex(randomblob(16))), maj = $_maintenant WHERE uid IS NULL');
    }

    // Les champs de mesure installés d'office sont les mêmes sur tous les
    // téléphones : même uid partout, pour ne pas les retrouver en double.
    if (tables.contains('champs_mesure')) {
      await db.execute("UPDATE champs_mesure SET uid = 'champ-defaut-' || id WHERE id <= ?",
          [nombreChampsParDefaut]);
    }

    for (final t in tables) {
      await _suivreModifications(db, t);
    }

    for (final MapEntry(key: lien, value: (parent, cle)) in _liaisons.entries) {
      if (!tables.contains(parent) || !await _tableExiste(db, lien)) continue;
      for (final (evenement, ligne) in [('INSERT', 'NEW'), ('UPDATE', 'NEW'), ('DELETE', 'OLD')]) {
        await db.execute('''
          CREATE TRIGGER sync_${lien}_${evenement.toLowerCase()} AFTER $evenement ON $lien
          BEGIN
            UPDATE $parent SET maj = $_maintenant, envoye = 0 WHERE id = $ligne.$cle;
          END''');
      }
    }
  }

  /// v4 : le tissu unique de chaque commande devient le premier de sa liste.
  static Future<void> _ajouterColonnesSuivi(Database db, String t) async {
    await db.execute('ALTER TABLE $t ADD COLUMN uid TEXT');
    await db.execute('ALTER TABLE $t ADD COLUMN maj INTEGER NOT NULL DEFAULT 0');
    await db.execute('ALTER TABLE $t ADD COLUMN envoye INTEGER NOT NULL DEFAULT 0');
  }

  /// Déclencheurs de suivi d'une table (toutes ses fiches ont déjà un uid).
  static Future<void> _suivreModifications(Database db, String t) async {
    await db.execute('CREATE UNIQUE INDEX idx_${t}_uid ON $t(uid)');
    await db.execute('''
      CREATE TRIGGER sync_${t}_ajout AFTER INSERT ON $t WHEN NEW.uid IS NULL
      BEGIN
        UPDATE $t SET uid = lower(hex(randomblob(16))), maj = $_maintenant, envoye = 0
        WHERE rowid = NEW.rowid;
      END''');
    await db.execute('''
      CREATE TRIGGER sync_${t}_modif AFTER UPDATE ON $t
      WHEN NEW.maj IS OLD.maj AND NEW.envoye IS OLD.envoye
      BEGIN
        UPDATE $t SET maj = $_maintenant, envoye = 0 WHERE rowid = NEW.rowid;
      END''');
    await db.execute('''
      CREATE TRIGGER sync_${t}_suppr AFTER DELETE ON $t WHEN OLD.uid IS NOT NULL
      BEGIN
        INSERT INTO suppressions (table_nom, uid, le) VALUES ('$t', OLD.uid, $_maintenant);
      END''');
  }

  static Future<void> _reprendreTissus(Database db) async {
    final colonnes = (await db.rawQuery('PRAGMA table_info(commandes)'))
        .map((c) => c['name'] as String)
        .toSet();
    if (!colonnes.contains('tissu_source')) return;
    final avecPhoto = colonnes.contains('tissu_photo');
    final rows = await db.query('commandes',
        columns: ['id', 'tissu_source', if (avecPhoto) 'tissu_photo']);
    final batch = db.batch();
    for (final r in rows) {
      final photo = avecPhoto ? r['tissu_photo'] as String? : null;
      batch.update(
        'commandes',
        {
          'tissus': jsonEncode([
            {'source': (r['tissu_source'] as String?) ?? 'client', 'photo': ?photo},
          ]),
        },
        where: 'id = ?',
        whereArgs: [r['id']],
      );
    }
    await batch.commit(noResult: true);
  }

  static Future<void> _createSchema(Database db) async {
    final batch = db.batch();
    batch.execute('''
      CREATE TABLE clients (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        nom TEXT NOT NULL,
        prenom TEXT NOT NULL DEFAULT '',
        telephone TEXT NOT NULL DEFAULT '',
        sexe TEXT NOT NULL DEFAULT 'F',
        quartier TEXT NOT NULL DEFAULT '',
        photo TEXT,
        note TEXT NOT NULL DEFAULT '',
        archive INTEGER NOT NULL DEFAULT 0,
        cree_le TEXT NOT NULL
      )''');
    batch.execute('CREATE INDEX idx_clients_nom ON clients(nom, prenom)');
    batch.execute('CREATE INDEX idx_clients_tel ON clients(telephone)');

    batch.execute('''
      CREATE TABLE champs_mesure (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        libelle TEXT NOT NULL,
        gabarit TEXT NOT NULL,
        ordre INTEGER NOT NULL,
        unite TEXT NOT NULL DEFAULT 'cm',
        actif INTEGER NOT NULL DEFAULT 1,
        min_val REAL,
        max_val REAL
      )''');

    batch.execute('''
      CREATE TABLE prises_mesure (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        client_id INTEGER NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
        gabarit TEXT NOT NULL,
        type_vetement TEXT NOT NULL DEFAULT 'ensemble',
        date TEXT NOT NULL,
        remarque TEXT NOT NULL DEFAULT ''
      )''');
    batch.execute('CREATE INDEX idx_prises_client ON prises_mesure(client_id, date)');

    batch.execute('''
      CREATE TABLE valeurs_mesure (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        prise_id INTEGER NOT NULL REFERENCES prises_mesure(id) ON DELETE CASCADE,
        champ_id INTEGER NOT NULL REFERENCES champs_mesure(id),
        valeur REAL NOT NULL,
        remarque TEXT NOT NULL DEFAULT ''
      )''');

    batch.execute('''
      CREATE TABLE modeles (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        nom TEXT NOT NULL,
        categorie TEXT NOT NULL,
        prix_indicatif INTEGER,
        delai_jours INTEGER,
        photos TEXT NOT NULL DEFAULT '[]',
        cree_le TEXT NOT NULL,
        actif INTEGER NOT NULL DEFAULT 1
      )''');

    batch.execute('''
      CREATE TABLE commandes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        client_id INTEGER NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
        prise_id INTEGER REFERENCES prises_mesure(id),
        date_commande TEXT NOT NULL,
        tissus TEXT NOT NULL DEFAULT '[]',
        quantite INTEGER NOT NULL DEFAULT 1,
        prix_total INTEGER NOT NULL DEFAULT 0,
        avance INTEGER NOT NULL DEFAULT 0,
        statut TEXT NOT NULL DEFAULT 'en_cours',
        date_rdv TEXT NOT NULL,
        date_rdv_manuelle INTEGER NOT NULL DEFAULT 0,
        note TEXT NOT NULL DEFAULT '',
        photos_modele TEXT NOT NULL DEFAULT '[]'
      )''');
    batch.execute('CREATE INDEX idx_commandes_rdv ON commandes(date_rdv, statut)');
    batch.execute('CREATE INDEX idx_commandes_client ON commandes(client_id)');

    batch.execute(_tablePaiements);
    batch.execute(_indexPaiements);

    batch.execute('''
      CREATE TABLE commande_modeles (
        commande_id INTEGER NOT NULL REFERENCES commandes(id) ON DELETE CASCADE,
        modele_id INTEGER NOT NULL REFERENCES modeles(id),
        PRIMARY KEY (commande_id, modele_id)
      )''');

    batch.execute('''
      CREATE TABLE rendez_vous (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        commande_id INTEGER REFERENCES commandes(id) ON DELETE CASCADE,
        client_id INTEGER NOT NULL REFERENCES clients(id) ON DELETE CASCADE,
        type TEXT NOT NULL,
        date_heure TEXT NOT NULL,
        rappel_envoye INTEGER NOT NULL DEFAULT 0,
        statut TEXT NOT NULL DEFAULT 'prevu',
        note TEXT NOT NULL DEFAULT ''
      )''');
    batch.execute('CREATE INDEX idx_rdv_date ON rendez_vous(date_heure)');

    batch.execute('''
      CREATE TABLE parametres (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        nom_atelier TEXT NOT NULL DEFAULT 'Mon atelier',
        logo TEXT,
        telephone TEXT NOT NULL DEFAULT '',
        jours_travailles TEXT NOT NULL DEFAULT '1,2,3,4,5,6',
        jours_feries TEXT NOT NULL DEFAULT '',
        capacite_jour INTEGER NOT NULL DEFAULT 5,
        delai_defaut INTEGER NOT NULL DEFAULT 7,
        jours_par_piece_supp INTEGER NOT NULL DEFAULT 1,
        unite TEXT NOT NULL DEFAULT 'cm',
        ${_colonnesNotifications.join(',\n        ')},
        $_colonneVerrou,
        ${_colonnesApparence.join(',\n        ')},
        $_colonneBiometrie
      )''');

    batch.execute('''
      CREATE TABLE periodes_forte_demande (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        libelle TEXT NOT NULL,
        debut TEXT NOT NULL,
        fin TEXT NOT NULL,
        jours_supp INTEGER NOT NULL
      )''');

    batch.execute(_tableUtilisateurs);
    await batch.commit(noResult: true);
    await _creerTablesSynchroCloud(db);
  }

  /// Gabarit par défaut (F-M2) : libellé, plage habituelle en cm (alerte hors plage).
  static const List<(String, double, double)> champsParDefaut = [
    ('Tour de cou', 25, 60),
    ('Épaules', 25, 70),
    ('Poitrine', 40, 200),
    ('Taille', 35, 200),
    ('Bassin', 40, 220),
    ('Longueur buste', 20, 80),
    ('Longueur manche', 10, 90),
    ('Tour de bras', 10, 70),
    ('Poignet', 8, 35),
    ('Longueur totale', 40, 200),
    ('Tour de cuisse', 20, 100),
    ('Longueur pantalon', 30, 130),
    ('Bas de pantalon', 10, 60),
    ('Longueur jupe/pagne', 30, 130),
  ];

  static Future<void> _seed(Database db) async {
    final batch = db.batch();
    for (final gabarit in ['homme', 'femme', 'enfant']) {
      var ordre = 0;
      for (final (libelle, min, max) in champsParDefaut) {
        // La longueur jupe/pagne est masquée par défaut pour le gabarit homme.
        final actif = !(gabarit == 'homme' && libelle == 'Longueur jupe/pagne');
        batch.insert('champs_mesure', {
          'libelle': libelle,
          'gabarit': gabarit,
          'ordre': ordre++,
          'unite': 'cm',
          'actif': actif ? 1 : 0,
          // Plages plus basses pour les enfants.
          'min_val': gabarit == 'enfant' ? min / 3 : min,
          'max_val': max,
        });
      }
    }
    batch.insert('parametres', {'id': 1});
    batch.insert('utilisateurs', {'nom': 'Administrateur', 'role': 'admin'});
    await batch.commit(noResult: true);
  }
}
