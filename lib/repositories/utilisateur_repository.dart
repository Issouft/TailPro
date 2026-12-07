import 'package:sqflite/sqflite.dart';

import '../models/utilisateur.dart';
import '../services/code_pin.dart';

class UtilisateurRepository {
  UtilisateurRepository(this._db);

  final Database _db;

  /// Administrateurs d'abord, puis par nom.
  Future<List<Utilisateur>> liste() async {
    final rows = await _db.query(
      'utilisateurs',
      orderBy: "CASE role WHEN 'admin' THEN 0 ELSE 1 END, nom COLLATE NOCASE",
    );
    return rows.map(Utilisateur.fromMap).toList();
  }

  Future<int> ajouter({required String nom, required String role, required String pin}) =>
      _db.insert('utilisateurs', {
        'nom': nom,
        'role': role,
        'pin': CodePin.empreinte(pin),
      });

  Future<void> renommer(int id, String nom) => _maj(id, {'nom': nom});

  /// Un employé n'a pas de code de secours : il est effacé en perdant le rôle d'admin.
  Future<void> changerRole(int id, String role) => _maj(id, {
        'role': role,
        if (role != Utilisateur.roleAdmin) 'secours': null,
      });

  /// [pin] null : retire le code (et le code de secours qui va avec).
  Future<void> definirPin(int id, String? pin) => _maj(id, {
        'pin': pin == null ? null : CodePin.empreinte(pin),
        if (pin == null) 'secours': null,
      });

  /// Crée un nouveau code de secours et le renvoie en clair (à montrer une seule fois).
  Future<String> nouveauSecours(int id) async {
    final code = CodePin.nouveauCodeSecours();
    await _maj(id, {'secours': CodePin.empreinte(CodePin.normaliserSecours(code))});
    return code;
  }

  Future<void> supprimer(int id) => _db.delete('utilisateurs', where: 'id = ?', whereArgs: [id]);

  Future<void> _maj(int id, Map<String, Object?> valeurs) =>
      _db.update('utilisateurs', valeurs, where: 'id = ?', whereArgs: [id]);
}
