import 'package:sqflite/sqflite.dart';

import '../models/rendez_vous.dart';

class RdvRepository {
  RdvRepository(this._db);

  final Database _db;

  /// Rendez-vous non annulés entre [debut] (inclus) et [fin] (exclu).
  Future<List<RendezVous>> entre(DateTime debut, DateTime fin) async {
    final rows = await _db.rawQuery('''
      SELECT r.*, (cl.prenom || ' ' || cl.nom) AS client_nom, cl.telephone AS client_tel
      FROM rendez_vous r JOIN clients cl ON cl.id = r.client_id
      WHERE r.date_heure >= ? AND r.date_heure < ? AND r.statut != 'annule'
      ORDER BY r.date_heure''', [debut.toIso8601String(), fin.toIso8601String()]);
    return rows.map(RendezVous.fromMap).toList();
  }

  /// Rendez-vous non annulés d'un client donné (les plus récents en premier).
  Future<List<RendezVous>> parClient(int clientId) async {
    final rows = await _db.rawQuery('''
      SELECT r.*, (cl.prenom || ' ' || cl.nom) AS client_nom, cl.telephone AS client_tel
      FROM rendez_vous r JOIN clients cl ON cl.id = r.client_id
      WHERE r.client_id = ? AND r.statut != 'annule'
      ORDER BY r.date_heure DESC''', [clientId]);
    return rows.map(RendezVous.fromMap).toList();
  }

  Future<int> enregistrer(RendezVous r) async {
    if (r.id == null) return _db.insert('rendez_vous', r.toMap());
    await _db.update('rendez_vous', r.toMap(), where: 'id = ?', whereArgs: [r.id]);
    return r.id!;
  }

  Future<void> changerStatut(int id, String statut) =>
      _db.update('rendez_vous', {'statut': statut}, where: 'id = ?', whereArgs: [id]);

  Future<void> supprimer(int id) => _db.delete('rendez_vous', where: 'id = ?', whereArgs: [id]);
}
