import 'package:sqflite/sqflite.dart';

import '../core/database.dart';
import '../repositories/etat_synchro_repository.dart';

/// Document synchronisé entre SQLite et Firestore.
class DocumentDistant {
  const DocumentDistant({
    required this.table,
    required this.uid,
    required this.maj,
    this.supprime = false,
    this.champs = const {},
  });

  final String table;
  final String uid;
  final int maj;
  final bool supprime;
  final Map<String, Object?> champs;
}

/// Résumé d'un cycle de synchronisation.
class ResultatSynchro {
  const ResultatSynchro({
    this.envoyes = 0,
    this.recus = 0,
    this.suppressionsEnvoyees = 0,
    this.suppressionsRecues = 0,
  });

  final int envoyes;
  final int recus;
  final int suppressionsEnvoyees;
  final int suppressionsRecues;
}

/// Contrat backend de synchronisation (implémenté par Firestore en production).
abstract class SyncBackend {
  Future<void> envoyerLot(String atelierId, List<DocumentDistant> documents);

  Future<List<DocumentDistant>> lireDepuis(String atelierId, int depuisMs);
}

/// Implémentation mémoire pour les tests et la prévisualisation locale.
class SyncBackendMemoire implements SyncBackend {
  final Map<String, Map<String, DocumentDistant>> _stock = {};

  String _cle(String table, String uid) => '$table::$uid';

  @override
  Future<void> envoyerLot(String atelierId, List<DocumentDistant> documents) async {
    final map = _stock.putIfAbsent(atelierId, () => {});
    for (final doc in documents) {
      final k = _cle(doc.table, doc.uid);
      final existant = map[k];
      if (existant == null || doc.maj >= existant.maj) {
        map[k] = doc;
      }
    }
  }

  @override
  Future<List<DocumentDistant>> lireDepuis(String atelierId, int depuisMs) async {
    final map = _stock[atelierId];
    if (map == null) return const [];
    return map.values.where((d) => d.maj >= depuisMs).toList();
  }
}

/// Moteur de synchronisation bidirectionnelle hors-ligne d'abord (SQLite <-> Cloud).
/// S'appuie sur les colonnes `uid`, `maj`, `envoye` et les triggers SQLite v8.
class SyncService {
  SyncService({
    required Database db,
    required EtatSynchroRepository etatRepo,
    required SyncBackend backend,
  }) : this._(db, etatRepo, backend);

  SyncService._(this._db, this._etatRepo, this._backend);

  final Database _db;
  final EtatSynchroRepository _etatRepo;
  final SyncBackend _backend;

  /// Ordre topologique garantissant la résolution des clés étrangères.
  static const ordreTables = [
    'champs_mesure',
    'clients',
    'modeles',
    'prises_mesure',
    'commandes',
    'paiements',
    'rendez_vous',
    'periodes_forte_demande',
  ];

  /// Compte les modifications locales en attente d'envoi.
  Future<int> compterEnAttente() async {
    var total = 0;
    for (final t in ordreTables) {
      final r = await _db.rawQuery('SELECT COUNT(*) FROM $t WHERE envoye = 0');
      total += Sqflite.firstIntValue(r) ?? 0;
    }
    final s = await _db.rawQuery('SELECT COUNT(*) FROM suppressions WHERE envoye = 0');
    total += Sqflite.firstIntValue(s) ?? 0;
    return total;
  }

  /// Exécute un cycle complet : Push des modifications locales puis Pull des changements distants.
  Future<ResultatSynchro> synchroniser() async {
    final etat = await _etatRepo.lire();
    final atelierId = etat.atelierId;
    if (atelierId == null || atelierId.isEmpty) {
      return const ResultatSynchro();
    }

    final push = await _pousser(
      atelierId,
      peutSupprimer: etat.permissions.supprimer || etat.estProprietaire,
    );
    final pull = await _tirer(atelierId, etat.derniereSynchroMs);

    return ResultatSynchro(
      envoyes: push.envoyes,
      suppressionsEnvoyees: push.suppressions,
      recus: pull.recus,
      suppressionsRecues: pull.suppressions,
    );
  }

  Future<({int envoyes, int suppressions})> _pousser(
    String atelierId, {
    required bool peutSupprimer,
  }) async {
    final lot = <DocumentDistant>[];
    final aMarquer = <(String table, String uid)>[];

    for (final table in ordreTables) {
      final rows = await _db.query(table, where: 'envoye = 0');
      for (final row in rows) {
        final uid = row['uid'] as String?;
        if (uid == null || uid.isEmpty) continue;
        final maj = (row['maj'] as int?) ?? DateTime.now().millisecondsSinceEpoch;
        final champs = await _serialiserLigne(table, row);
        if (champs == null) continue;
        lot.add(DocumentDistant(table: table, uid: uid, maj: maj, champs: champs));
        aMarquer.add((table, uid));
      }
    }

    final supprRows = await _db.query('suppressions', where: 'envoye = 0');
    final supprIds = <int>[];
    var nbSuppr = 0;
    for (final s in supprRows) {
      final id = s['id'] as int;
      final table = s['table_nom'] as String;
      final uid = s['uid'] as String;
      final le = (s['le'] as int?) ?? DateTime.now().millisecondsSinceEpoch;
      if (peutSupprimer && AppDatabase.tablesSynchronisees.contains(table)) {
        lot.add(DocumentDistant(table: table, uid: uid, maj: le, supprime: true));
        nbSuppr++;
      }
      supprIds.add(id);
    }

    if (lot.isNotEmpty) {
      await _backend.envoyerLot(atelierId, lot);
    }

    if (aMarquer.isNotEmpty || supprIds.isNotEmpty) {
      await _db.transaction((txn) async {
        for (final (table, uid) in aMarquer) {
          await txn.update(table, {'envoye': 1}, where: 'uid = ?', whereArgs: [uid]);
        }
        for (final id in supprIds) {
          await txn.update('suppressions', {'envoye': 1}, where: 'id = ?', whereArgs: [id]);
        }
      });
    }

    return (envoyes: aMarquer.length, suppressions: nbSuppr);
  }

  Future<({int recus, int suppressions})> _tirer(String atelierId, int depuisMs) async {
    final distants = await _backend.lireDepuis(atelierId, depuisMs);
    if (distants.isEmpty) return (recus: 0, suppressions: 0);

    final parTable = <String, List<DocumentDistant>>{};
    var maxMaj = depuisMs;
    for (final d in distants) {
      parTable.putIfAbsent(d.table, () => []).add(d);
      if (d.maj > maxMaj) maxMaj = d.maj;
    }

    var recus = 0;
    var suppressions = 0;

    // 1. Applique les insertions/mises à jour dans l'ordre topologique.
    for (final table in ordreTables) {
      final docs = parTable[table] ?? const [];
      for (final doc in docs) {
        if (doc.supprime) continue;
        final applique = await _appliquerDocument(doc);
        if (applique) recus++;
      }
    }

    // 2. Applique les suppressions (tombstones) dans l'ordre inverse des FK.
    for (final table in ordreTables.reversed) {
      final docs = parTable[table] ?? const [];
      for (final doc in docs) {
        if (!doc.supprime) continue;
        final supprime = await _appliquerSuppression(doc);
        if (supprime) suppressions++;
      }
    }

    if (maxMaj > depuisMs) {
      await _etatRepo.majDerniereSynchro(maxMaj);
    }
    return (recus: recus, suppressions: suppressions);
  }

  Future<Map<String, Object?>?> _serialiserLigne(String table, Map<String, Object?> row) async {
    switch (table) {
      case 'champs_mesure':
        return {
          'libelle': row['libelle'],
          'gabarit': row['gabarit'],
          'ordre': row['ordre'],
          'unite': row['unite'],
          'actif': row['actif'],
          'min_val': row['min_val'],
          'max_val': row['max_val'],
        };
      case 'clients':
        return {
          'nom': row['nom'],
          'prenom': row['prenom'],
          'telephone': row['telephone'],
          'sexe': row['sexe'],
          'quartier': row['quartier'],
          'photo': row['photo'],
          'note': row['note'],
          'archive': row['archive'],
          'cree_le': row['cree_le'],
        };
      case 'modeles':
        return {
          'nom': row['nom'],
          'categorie': row['categorie'],
          'prix_indicatif': row['prix_indicatif'],
          'delai_jours': row['delai_jours'],
          'photos': row['photos'],
          'cree_le': row['cree_le'],
          'actif': row['actif'],
        };
      case 'prises_mesure':
        final clientUid = await _uidDepuisId('clients', row['client_id'] as int);
        if (clientUid == null) return null;
        final valeursRows = await _db.query(
          'valeurs_mesure',
          where: 'prise_id = ?',
          whereArgs: [row['id']],
        );
        final valeurs = <Map<String, Object?>>[];
        for (final v in valeursRows) {
          final champUid = await _uidDepuisId('champs_mesure', v['champ_id'] as int);
          if (champUid == null) continue;
          valeurs.add({
            'champ_uid': champUid,
            'valeur': v['valeur'],
            'remarque': v['remarque'],
          });
        }
        return {
          'client_uid': clientUid,
          'gabarit': row['gabarit'],
          'type_vetement': row['type_vetement'],
          'date': row['date'],
          'remarque': row['remarque'],
          'valeurs': valeurs,
        };
      case 'commandes':
        final clientUid = await _uidDepuisId('clients', row['client_id'] as int);
        if (clientUid == null) return null;
        final priseId = row['prise_id'] as int?;
        final priseUid = priseId == null ? null : await _uidDepuisId('prises_mesure', priseId);
        final liens = await _db.query(
          'commande_modeles',
          where: 'commande_id = ?',
          whereArgs: [row['id']],
        );
        final modeleUids = <String>[];
        for (final l in liens) {
          final mUid = await _uidDepuisId('modeles', l['modele_id'] as int);
          if (mUid != null) modeleUids.add(mUid);
        }
        return {
          'client_uid': clientUid,
          'prise_uid': priseUid,
          'date_commande': row['date_commande'],
          'tissus': row['tissus'],
          'quantite': row['quantite'],
          'prix_total': row['prix_total'],
          'avance': row['avance'],
          'statut': row['statut'],
          'date_rdv': row['date_rdv'],
          'date_rdv_manuelle': row['date_rdv_manuelle'],
          'note': row['note'],
          'photos_modele': row['photos_modele'],
          'modele_uids': modeleUids,
        };
      case 'paiements':
        final cmdUid = await _uidDepuisId('commandes', row['commande_id'] as int);
        if (cmdUid == null) return null;
        return {
          'commande_uid': cmdUid,
          'montant': row['montant'],
          'date': row['date'],
          'moyen': row['moyen'],
          'encaisse_par': row['encaisse_par'],
        };
      case 'rendez_vous':
        final clientUid = await _uidDepuisId('clients', row['client_id'] as int);
        if (clientUid == null) return null;
        final cmdId = row['commande_id'] as int?;
        final cmdUid = cmdId == null ? null : await _uidDepuisId('commandes', cmdId);
        return {
          'client_uid': clientUid,
          'commande_uid': cmdUid,
          'type': row['type'],
          'date_heure': row['date_heure'],
          'rappel_envoye': row['rappel_envoye'],
          'statut': row['statut'],
          'note': row['note'],
        };
      case 'periodes_forte_demande':
        return {
          'libelle': row['libelle'],
          'debut': row['debut'],
          'fin': row['fin'],
          'jours_supp': row['jours_supp'],
        };
      default:
        return null;
    }
  }

  Future<bool> _appliquerDocument(DocumentDistant doc) async {
    final existantes = await _db.query(
      doc.table,
      columns: ['id', 'maj'],
      where: 'uid = ?',
      whereArgs: [doc.uid],
    );
    final existante = existantes.firstOrNull;
    final majLocale = (existante?['maj'] as int?) ?? -1;
    // Résolution de conflit Last-Write-Wins : ne pas écraser une fiche locale plus récente.
    if (existante != null && majLocale >= doc.maj) return false;

    final c = doc.champs;
    switch (doc.table) {
      case 'champs_mesure':
        await _upsertSimple(doc, {
          'libelle': c['libelle'] ?? '',
          'gabarit': c['gabarit'] ?? 'femme',
          'ordre': c['ordre'] ?? 0,
          'unite': c['unite'] ?? 'cm',
          'actif': c['actif'] ?? 1,
          'min_val': c['min_val'],
          'max_val': c['max_val'],
        }, existante?['id'] as int?);
        return true;

      case 'clients':
        await _upsertSimple(doc, {
          'nom': c['nom'] ?? '',
          'prenom': c['prenom'] ?? '',
          'telephone': c['telephone'] ?? '',
          'sexe': c['sexe'] ?? 'F',
          'quartier': c['quartier'] ?? '',
          'photo': c['photo'],
          'note': c['note'] ?? '',
          'archive': c['archive'] ?? 0,
          'cree_le': c['cree_le'] ?? DateTime.now().toIso8601String(),
        }, existante?['id'] as int?);
        return true;

      case 'modeles':
        await _upsertSimple(doc, {
          'nom': c['nom'] ?? '',
          'categorie': c['categorie'] ?? '',
          'prix_indicatif': c['prix_indicatif'],
          'delai_jours': c['delai_jours'],
          'photos': c['photos'] ?? '[]',
          'cree_le': c['cree_le'] ?? DateTime.now().toIso8601String(),
          'actif': c['actif'] ?? 1,
        }, existante?['id'] as int?);
        return true;

      case 'prises_mesure':
        final clientId = await _idDepuisUid('clients', c['client_uid'] as String?);
        if (clientId == null) return false;
        final priseId = await _upsertSimple(doc, {
          'client_id': clientId,
          'gabarit': c['gabarit'] ?? 'femme',
          'type_vetement': c['type_vetement'] ?? 'ensemble',
          'date': c['date'] ?? DateTime.now().toIso8601String(),
          'remarque': c['remarque'] ?? '',
        }, existante?['id'] as int?);
        final rawValeurs = c['valeurs'];
        if (rawValeurs is List) {
          await _db.delete('valeurs_mesure', where: 'prise_id = ?', whereArgs: [priseId]);
          for (final item in rawValeurs) {
            if (item is! Map) continue;
            final champId = await _idDepuisUid('champs_mesure', item['champ_uid'] as String?);
            if (champId == null) continue;
            await _db.insert('valeurs_mesure', {
              'prise_id': priseId,
              'champ_id': champId,
              'valeur': (item['valeur'] as num?)?.toDouble() ?? 0.0,
              'remarque': (item['remarque'] as String?) ?? '',
            });
          }
          // Les triggers sur `valeurs_mesure` ont pu marquer le parent sale : on restaure maj/envoye.
          await _restaurerSuivi('prises_mesure', priseId, maj: doc.maj, envoye: 1);
        }
        return true;

      case 'commandes':
        final clientId = await _idDepuisUid('clients', c['client_uid'] as String?);
        if (clientId == null) return false;
        final priseId = await _idDepuisUid('prises_mesure', c['prise_uid'] as String?);
        final cmdId = await _upsertSimple(doc, {
          'client_id': clientId,
          'prise_id': priseId,
          'date_commande': c['date_commande'] ?? DateTime.now().toIso8601String(),
          'tissus': c['tissus'] ?? '[]',
          'quantite': c['quantite'] ?? 1,
          'prix_total': c['prix_total'] ?? 0,
          'avance': c['avance'] ?? 0,
          'statut': c['statut'] ?? 'en_cours',
          'date_rdv': c['date_rdv'] ?? DateTime.now().toIso8601String(),
          'date_rdv_manuelle': c['date_rdv_manuelle'] ?? 0,
          'note': c['note'] ?? '',
          'photos_modele': c['photos_modele'] ?? '[]',
        }, existante?['id'] as int?);
        final rawModeles = c['modele_uids'];
        if (rawModeles is List) {
          await _db.delete('commande_modeles', where: 'commande_id = ?', whereArgs: [cmdId]);
          for (final mUid in rawModeles) {
            final mId = await _idDepuisUid('modeles', mUid as String?);
            if (mId == null) continue;
            await _db.insert(
              'commande_modeles',
              {'commande_id': cmdId, 'modele_id': mId},
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
          await _restaurerSuivi('commandes', cmdId, maj: doc.maj, envoye: 1);
        }
        return true;

      case 'paiements':
        final commandeId = await _idDepuisUid('commandes', c['commande_uid'] as String?);
        if (commandeId == null) return false;
        // Le cumul (`commandes.avance`) se recalcule tout seul ; il ne doit pas
        // remettre « à envoyer » une commande qui ne l'était pas.
        final avant = (await _db.query('commandes',
                columns: ['maj', 'envoye'], where: 'id = ?', whereArgs: [commandeId]))
            .single;
        await _upsertSimple(doc, {
          'commande_id': commandeId,
          'montant': c['montant'] ?? 0,
          'date': c['date'] ?? DateTime.now().toIso8601String(),
          'moyen': c['moyen'] ?? 'autre',
          'encaisse_par': c['encaisse_par'] ?? '',
        }, existante?['id'] as int?);
        await _restaurerSuivi('commandes', commandeId,
            maj: avant['maj'] as int, envoye: avant['envoye'] as int);
        return true;

      case 'rendez_vous':
        final clientId = await _idDepuisUid('clients', c['client_uid'] as String?);
        if (clientId == null) return false;
        final cmdId = await _idDepuisUid('commandes', c['commande_uid'] as String?);
        await _upsertSimple(doc, {
          'client_id': clientId,
          'commande_id': cmdId,
          'type': c['type'] ?? 'essayage',
          'date_heure': c['date_heure'] ?? DateTime.now().toIso8601String(),
          'rappel_envoye': c['rappel_envoye'] ?? 0,
          'statut': c['statut'] ?? 'prevu',
          'note': c['note'] ?? '',
        }, existante?['id'] as int?);
        return true;

      case 'periodes_forte_demande':
        await _upsertSimple(doc, {
          'libelle': c['libelle'] ?? '',
          'debut': c['debut'] ?? '',
          'fin': c['fin'] ?? '',
          'jours_supp': c['jours_supp'] ?? 0,
        }, existante?['id'] as int?);
        return true;

      default:
        return false;
    }
  }

  Future<int> _upsertSimple(
    DocumentDistant doc,
    Map<String, Object?> valeurs,
    int? existantId,
  ) async {
    final data = <String, Object?>{
      ...valeurs,
      'uid': doc.uid,
      'maj': doc.maj,
      'envoye': 1,
    };
    if (existantId != null) {
      await _db.update(doc.table, data, where: 'id = ?', whereArgs: [existantId]);
      return existantId;
    }
    return _db.insert(doc.table, data);
  }

  /// Remet `maj` et `envoye` d'une fiche aux valeurs données. Réécrire des valeurs
  /// identiques déclencherait le suivi SQLite (la fiche partirait « à envoyer ») :
  /// on n'écrit donc que si elles ont changé.
  Future<void> _restaurerSuivi(String table, int id, {required int maj, required int envoye}) =>
      _db.rawUpdate(
        'UPDATE $table SET maj = ?, envoye = ? WHERE id = ? AND (maj IS NOT ? OR envoye IS NOT ?)',
        [maj, envoye, id, maj, envoye],
      );

  Future<bool> _appliquerSuppression(DocumentDistant doc) async {
    final supprimes = await _db.delete(doc.table, where: 'uid = ?', whereArgs: [doc.uid]);
    if (supprimes > 0) {
      // Le trigger AFTER DELETE a ajouté une ligne dans `suppressions` : on la marque envoyée
      // pour éviter de renvoyer en boucle la suppression reçue du serveur.
      await _db.update(
        'suppressions',
        {'envoye': 1},
        where: 'table_nom = ? AND uid = ?',
        whereArgs: [doc.table, doc.uid],
      );
      return true;
    }
    return false;
  }

  Future<String?> _uidDepuisId(String table, int id) async {
    final r = await _db.query(table, columns: ['uid'], where: 'id = ?', whereArgs: [id]);
    return r.firstOrNull?['uid'] as String?;
  }

  Future<int?> _idDepuisUid(String table, String? uid) async {
    if (uid == null || uid.isEmpty) return null;
    final r = await _db.query(table, columns: ['id'], where: 'uid = ?', whereArgs: [uid]);
    return r.firstOrNull?['id'] as int?;
  }
}
