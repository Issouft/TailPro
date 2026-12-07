import 'package:sqflite/sqflite.dart';

import '../core/format.dart';
import '../models/client.dart';

class ClientRepository {
  ClientRepository(this._db);

  final Database _db;

  /// Recherche par nom, prénom ou téléphone (F-C2), triée par ordre alphabétique.
  Future<List<Client>> rechercher(String texte, {bool archives = false}) async {
    final t = texte.trim();
    final where = <String>['archive = ?'];
    final args = <Object?>[archives ? 1 : 0];
    if (t.isNotEmpty) {
      final chiffres = t.replaceAll(RegExp(r'\D'), '');
      final conditions = [
        "(prenom || ' ' || nom) LIKE ?",
        "(nom || ' ' || prenom) LIKE ?",
      ];
      args.addAll(['%$t%', '%$t%']);
      if (chiffres.length >= 2) {
        conditions.add("REPLACE(telephone, ' ', '') LIKE ?");
        args.add('%$chiffres%');
      }
      where.add('(${conditions.join(' OR ')})');
    }
    final rows = await _db.query(
      'clients',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'nom COLLATE NOCASE, prenom COLLATE NOCASE',
    );
    return rows.map(Client.fromMap).toList();
  }

  Future<Client?> parId(int id) async {
    final rows = await _db.query('clients', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Client.fromMap(rows.first);
  }

  /// Clients ayant le même numéro (règle 4.3 : alerte de doublon, pas blocage).
  Future<List<Client>> doublonsTelephone(String telephone, {int? saufId}) async {
    final cible = telephoneNormalise(telephone);
    if (cible.length < 8) return [];
    final rows = await _db.query(
      'clients',
      where: "REPLACE(telephone, ' ', '') LIKE ?${saufId != null ? ' AND id != ?' : ''}",
      whereArgs: ['%$cible', ?saufId],
    );
    return rows
        .map(Client.fromMap)
        .where((c) => telephoneNormalise(c.telephone) == cible)
        .toList();
  }

  Future<int> enregistrer(Client c) async {
    if (c.id == null) return _db.insert('clients', c.toMap());
    await _db.update('clients', c.toMap(), where: 'id = ?', whereArgs: [c.id]);
    return c.id!;
  }

  Future<void> archiver(int id, bool archive) => _db.update(
        'clients',
        {'archive': archive ? 1 : 0},
        where: 'id = ?',
        whereArgs: [id],
      );

  /// Supprime le client et, en cascade, ses mesures, commandes et rendez-vous.
  Future<void> supprimer(int id) => _db.delete('clients', where: 'id = ?', whereArgs: [id]);
}
