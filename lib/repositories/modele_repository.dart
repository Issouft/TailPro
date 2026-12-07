import 'package:sqflite/sqflite.dart';

import '../models/modele.dart';

class ModeleRepository {
  ModeleRepository(this._db);

  final Database _db;

  Future<List<Modele>> liste({bool archives = false}) async {
    final rows = await _db.query(
      'modeles',
      where: 'actif = ?',
      whereArgs: [archives ? 0 : 1],
      orderBy: 'categorie, nom COLLATE NOCASE',
    );
    return rows.map(Modele.fromMap).toList();
  }

  Future<Modele?> parId(int id) async {
    final rows = await _db.query('modeles', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Modele.fromMap(rows.first);
  }

  /// Modèle du catalogue portant ce nom (casse et espaces ignorés), archivé compris ;
  /// un modèle actif passe avant un archivé.
  /// Comparaison faite en Dart : le LOWER de SQLite ignore les lettres accentuées.
  Future<Modele?> parNom(String nom) async {
    String normaliser(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    final cherche = normaliser(nom);
    final rows = await _db.query('modeles', orderBy: 'actif DESC, id');
    final trouve = rows.where((r) => normaliser(r['nom'] as String) == cherche).firstOrNull;
    return trouve == null ? null : Modele.fromMap(trouve);
  }

  Future<int> enregistrer(Modele m) async {
    if (m.id == null) return _db.insert('modeles', m.toMap());
    await _db.update('modeles', m.toMap(), where: 'id = ?', whereArgs: [m.id]);
    return m.id!;
  }

  Future<void> archiver(int id, bool archive) => _db.update(
      'modeles', {'actif': archive ? 0 : 1},
      where: 'id = ?', whereArgs: [id]);

  /// Nombre de commandes qui utilisent ce modèle.
  Future<int> utilisations(int id) async {
    final r = await _db.rawQuery(
        'SELECT COUNT(*) AS n FROM commande_modeles WHERE modele_id = ?', [id]);
    return r.first['n'] as int;
  }

  /// Supprime un modèle jamais commandé ; sinon l'archive (l'historique reste lisible).
  /// Renvoie vrai si le modèle a été réellement supprimé.
  Future<bool> supprimer(int id) async {
    if (await utilisations(id) > 0) {
      await archiver(id, true);
      return false;
    }
    await _db.delete('modeles', where: 'id = ?', whereArgs: [id]);
    return true;
  }
}
