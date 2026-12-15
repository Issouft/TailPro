import 'package:sqflite/sqflite.dart';

import '../core/format.dart';
import '../models/parametres.dart';

class ParametresRepository {
  ParametresRepository(this._db);

  final Database _db;

  Future<Parametres> lire() async {
    final rows = await _db.query('parametres', where: 'id = 1');
    return rows.isEmpty ? const Parametres() : Parametres.fromMap(rows.first);
  }

  Future<void> enregistrer(Parametres p) =>
      _db.update('parametres', p.toMap(), where: 'id = 1');

  Future<void> enregistrerVerrou(int minutes) =>
      _db.update('parametres', {'verrou_minutes': minutes}, where: 'id = 1');

  Future<void> enregistrerBiometrie(bool active) =>
      _db.update('parametres', {'biometrie_active': active ? 1 : 0}, where: 'id = 1');

  Future<void> enregistrerApparence({String? themeId, String? motifId}) {
    final valeurs = <String, Object?>{
      if (themeId != null) 'theme_id': themeId,
      if (motifId != null) 'motif_id': motifId,
    };
    if (valeurs.isEmpty) return Future.value();
    return _db.update('parametres', valeurs, where: 'id = 1');
  }

  Future<List<PeriodeForteDemande>> periodes() async {
    final rows = await _db.query('periodes_forte_demande', orderBy: 'debut');
    return rows.map(PeriodeForteDemande.fromMap).toList();
  }

  Future<void> ajouterPeriode(PeriodeForteDemande p) => _db.insert('periodes_forte_demande', {
        'libelle': p.libelle,
        'debut': isoJour(p.debut),
        'fin': isoJour(p.fin),
        'jours_supp': p.joursSupp,
      });

  Future<void> supprimerPeriode(int id) =>
      _db.delete('periodes_forte_demande', where: 'id = ?', whereArgs: [id]);

  /// Livraisons non annulées prévues par jour, à partir de [depuis] (charge de l'atelier).
  /// [saufCommandeId] : commande en cours de modification, à ne pas compter.
  Future<Map<DateTime, int>> livraisonsParJour(DateTime depuis, {int? saufCommandeId}) async {
    final rows = await _db.rawQuery('''
      SELECT date_rdv, COUNT(*) AS n FROM commandes
      WHERE date_rdv >= ? AND statut NOT IN ('livree', 'annulee') AND id != ?
      GROUP BY date_rdv''', [isoJour(depuis), saufCommandeId ?? -1]);
    return {
      for (final r in rows) jour(DateTime.parse(r['date_rdv'] as String)): r['n'] as int,
    };
  }
}
