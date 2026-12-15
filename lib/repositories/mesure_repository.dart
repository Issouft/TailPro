import 'package:sqflite/sqflite.dart';

import '../models/mesure.dart';

class MesureRepository {
  MesureRepository(this._db);

  final Database _db;

  Future<List<ChampMesure>> champs(String gabarit, {bool actifsSeulement = true}) async {
    final rows = await _db.query(
      'champs_mesure',
      where: actifsSeulement ? 'gabarit = ? AND actif = 1' : 'gabarit = ?',
      whereArgs: [gabarit],
      orderBy: 'ordre',
    );
    return rows.map(ChampMesure.fromMap).toList();
  }

  /// Ajout d'un champ personnalisé (F-M3), placé en fin de gabarit.
  Future<void> ajouterChamp(String gabarit, String libelle) async {
    final r = await _db.rawQuery(
      'SELECT COALESCE(MAX(ordre), -1) + 1 AS o FROM champs_mesure WHERE gabarit = ?',
      [gabarit],
    );
    await _db.insert('champs_mesure', {
      'libelle': libelle,
      'gabarit': gabarit,
      'ordre': r.first['o'] as int,
    });
  }

  Future<void> renommerChamp(int id, String libelle) =>
      _db.update('champs_mesure', {'libelle': libelle}, where: 'id = ?', whereArgs: [id]);

  /// Masquer plutôt que supprimer : les anciennes prises de mesures restent lisibles.
  Future<void> activerChamp(int id, bool actif) => _db.update(
      'champs_mesure', {'actif': actif ? 1 : 0},
      where: 'id = ?', whereArgs: [id]);

  /// Nouvelle prise datée ; les précédentes sont conservées (F-M5).
  Future<int> enregistrerPrise(PriseMesure prise) => _db.transaction((txn) async {
        final id = await txn.insert('prises_mesure', {
          'client_id': prise.clientId,
          'gabarit': prise.gabarit,
          'type_vetement': prise.typeVetement,
          'date': prise.date.toIso8601String(),
          'remarque': prise.remarque,
        });
        final batch = txn.batch();
        for (final v in prise.valeurs) {
          batch.insert('valeurs_mesure', {
            'prise_id': id,
            'champ_id': v.champId,
            'valeur': v.valeur,
            'remarque': v.remarque,
          });
        }
        await batch.commit(noResult: true);
        return id;
      });

  /// Historique d'un client, de la plus récente à la plus ancienne.
  Future<List<PriseMesure>> historique(int clientId) async {
    final prises = await _db.query(
      'prises_mesure',
      where: 'client_id = ?',
      whereArgs: [clientId],
      orderBy: 'date DESC',
    );
    if (prises.isEmpty) return [];
    final ids = prises.map((p) => p['id']).toList();
    final valeurs = await _db.rawQuery('''
      SELECT v.*, c.libelle, c.unite FROM valeurs_mesure v
      JOIN champs_mesure c ON c.id = v.champ_id
      WHERE v.prise_id IN (${List.filled(ids.length, '?').join(',')})
      ORDER BY c.ordre''', ids);
    final parPrise = <int, List<ValeurMesure>>{};
    for (final v in valeurs) {
      parPrise.putIfAbsent(v['prise_id'] as int, () => []).add(ValeurMesure.fromMap(v));
    }
    return prises
        .map((p) => PriseMesure.fromMap(p, parPrise[p['id']] ?? const []))
        .toList();
  }

  Future<void> supprimerPrise(int id) =>
      _db.delete('prises_mesure', where: 'id = ?', whereArgs: [id]);
}
