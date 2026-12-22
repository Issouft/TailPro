import 'package:sqflite/sqflite.dart';

import '../core/format.dart';
import '../models/commande.dart';
import '../models/paiement.dart';
import '../models/suivi_client.dart';

/// Filtres de la liste des commandes.
enum FiltreCommandes {
  /// Pas encore livrées : enregistrées, en couture et prêtes.
  enCours('En cours'),
  pretes('Prêtes'),
  livrees('Livrées'),
  annulees('Annulées'),
  toutes('Toutes');

  const FiltreCommandes(this.libelle);
  final String libelle;
}

class CommandeRepository {
  CommandeRepository(this._db);

  final Database _db;

  static const _select = '''
    SELECT c.*, (cl.prenom || ' ' || cl.nom) AS client_nom, cl.telephone AS client_tel,
      (SELECT COALESCE(SUM(p.montant), 0) FROM paiements p
         WHERE p.commande_id = c.id) AS total_verse,
      (SELECT GROUP_CONCAT(m.nom, ', ') FROM commande_modeles cm
         JOIN modeles m ON m.id = cm.modele_id WHERE cm.commande_id = c.id) AS modeles_noms
    FROM commandes c JOIN clients cl ON cl.id = c.client_id''';

  Future<List<Commande>> _lire(String where, List<Object?> args, String orderBy) async {
    final rows = await _db.rawQuery('$_select WHERE $where ORDER BY $orderBy', args);
    if (rows.isEmpty) return [];
    final ids = rows.map((r) => r['id']).toList();
    final liens = await _db.query(
      'commande_modeles',
      where: 'commande_id IN (${List.filled(ids.length, '?').join(',')})',
      whereArgs: ids,
    );
    final parCommande = <int, List<int>>{};
    for (final l in liens) {
      parCommande.putIfAbsent(l['commande_id'] as int, () => []).add(l['modele_id'] as int);
    }
    return rows.map((r) => Commande.fromMap(r, parCommande[r['id']] ?? const [])).toList();
  }

  Future<List<Commande>> liste(FiltreCommandes filtre) => switch (filtre) {
        FiltreCommandes.enCours =>
          _lire("c.statut IN ('en_cours', 'prete')", [], 'c.date_rdv, c.id'),
        FiltreCommandes.pretes => _lire("c.statut = 'prete'", [], 'c.date_rdv, c.id'),
        FiltreCommandes.livrees => _lire("c.statut = 'livree'", [], 'c.date_rdv DESC, c.id DESC'),
        FiltreCommandes.annulees => _lire("c.statut = 'annulee'", [], 'c.date_rdv DESC, c.id DESC'),
        FiltreCommandes.toutes => _lire('1 = 1', [], 'c.date_rdv DESC, c.id DESC'),
      };

  Future<List<Commande>> parClient(int clientId) =>
      _lire('c.client_id = ?', [clientId], 'c.date_commande DESC');

  Future<Commande?> parId(int id) async {
    final r = await _lire('c.id = ?', [id], 'c.id');
    return r.firstOrNull;
  }

  /// Commandes non terminées dont la livraison tombe entre [debut] et [fin] inclus.
  Future<List<Commande>> livraisonsEntre(DateTime debut, DateTime fin) => _lire(
        "c.date_rdv BETWEEN ? AND ? AND c.statut NOT IN ('livree', 'annulee')",
        [isoJour(debut), isoJour(fin)],
        'c.date_rdv, c.id',
      );

  /// Commandes non terminées dont la date de livraison est passée.
  Future<List<Commande>> enRetard(DateTime aujourdhui) => _lire(
        "c.date_rdv < ? AND c.statut NOT IN ('livree', 'annulee')",
        [isoJour(aujourdhui)],
        'c.date_rdv, c.id',
      );

  /// À la création, l'avance devient le premier paiement ([moyen], [encaissePar]).
  /// Une modification ne touche jamais aux paiements.
  Future<int> enregistrer(
    Commande c, {
    MoyenPaiement moyen = MoyenPaiement.especes,
    String encaissePar = '',
  }) => _db.transaction((txn) async {
        int id;
        if (c.id == null) {
          id = await txn.insert('commandes', c.toMap());
          if (c.avance > 0) {
            await txn.insert('paiements', Paiement(
              commandeId: id,
              montant: c.avance,
              date: c.dateCommande,
              moyen: moyen,
              encaissePar: encaissePar,
            ).toMap());
          }
        } else {
          id = c.id!;
          await txn.update('commandes', c.toMap(), where: 'id = ?', whereArgs: [id]);
          await txn.delete('commande_modeles', where: 'commande_id = ?', whereArgs: [id]);
        }
        for (final m in c.modeleIds.toSet()) {
          await txn.insert('commande_modeles', {'commande_id': id, 'modele_id': m});
        }
        return id;
      });

  /// Statut résumé de chaque client ayant au moins une commande (liste des clients).
  Future<Map<int, SuiviClient>> suiviParClient(DateTime aujourdhui) async {
    final rows = await _db.query('commandes', columns: ['client_id', 'statut', 'date_rdv']);
    final parClient = <int, List<(StatutCommande, DateTime)>>{};
    for (final r in rows) {
      parClient.putIfAbsent(r['client_id'] as int, () => []).add((
        StatutCommande.depuisCode(r['statut'] as String),
        DateTime.parse(r['date_rdv'] as String),
      ));
    }
    return {
      for (final e in parClient.entries) e.key: SuiviClient.depuis(e.value, aujourdhui)!,
    };
  }

  /// Rattache un modèle du catalogue à une commande, sans toucher au reste
  /// (date de livraison comprise).
  Future<void> lierModele(int commandeId, int modeleId) => _db.insert(
        'commande_modeles',
        {'commande_id': commandeId, 'modele_id': modeleId},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );

  Future<void> changerStatut(int id, StatutCommande statut) => _db.update(
      'commandes', {'statut': statut.code},
      where: 'id = ?', whereArgs: [id]);

  Future<int> encaisser(Paiement p) => _db.insert('paiements', p.toMap());

  /// Paiements d'une commande, du plus ancien au plus récent.
  Future<List<Paiement>> paiements(int commandeId) async => [
        for (final r in await _db.query('paiements',
            where: 'commande_id = ?', whereArgs: [commandeId], orderBy: 'date, id'))
          Paiement.fromMap(r),
      ];

  /// Retire un paiement saisi par erreur.
  Future<void> supprimerPaiement(int id) =>
      _db.delete('paiements', where: 'id = ?', whereArgs: [id]);

  Future<void> supprimer(int id) => _db.delete('commandes', where: 'id = ?', whereArgs: [id]);
}
