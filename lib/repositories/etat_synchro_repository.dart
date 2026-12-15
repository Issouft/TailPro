import 'package:sqflite/sqflite.dart';

import '../models/membre_atelier.dart';
import '../models/permissions.dart';

/// État local de rattachement à un atelier cloud (cache hors-ligne).
class EtatSynchroLocal {
  const EtatSynchroLocal({
    this.atelierId,
    this.atelierNom = '',
    this.userUid,
    this.userEmail = '',
    this.userNom = '',
    this.rolePreset = RolePreset.chefAtelier,
    this.permissions = PermissionsAtelier.toutes,
    this.estProprietaire = false,
    this.derniereSynchroMs = 0,
    this.bienvenueVue = false,
  });

  final String? atelierId;
  final String atelierNom;
  final String? userUid;
  final String userEmail;
  final String userNom;
  final RolePreset rolePreset;
  final PermissionsAtelier permissions;
  final bool estProprietaire;
  final int derniereSynchroMs;
  final bool bienvenueVue;

  bool get estRattache => atelierId != null && atelierId!.isNotEmpty;

  MembreAtelier? toMembre() {
    if (!estRattache || userUid == null || userUid!.isEmpty) return null;
    return MembreAtelier(
      uid: userUid!,
      atelierId: atelierId!,
      nom: userNom,
      email: userEmail,
      rolePreset: rolePreset,
      permissions: permissions,
      estProprietaire: estProprietaire,
    );
  }

  factory EtatSynchroLocal.fromMap(Map<String, Object?> m) {
    final permsJson = (m['permissions_json'] as String?) ?? '';
    final atelierId = m['atelier_id'] as String?;
    return EtatSynchroLocal(
      atelierId: (atelierId == null || atelierId.isEmpty) ? null : atelierId,
      atelierNom: (m['atelier_nom'] as String?) ?? '',
      userUid: m['user_uid'] as String?,
      userEmail: (m['user_email'] as String?) ?? '',
      userNom: (m['user_nom'] as String?) ?? '',
      rolePreset: RolePreset.depuisId(m['role_preset'] as String?),
      permissions: permsJson.isEmpty
          ? PermissionsAtelier.toutes
          : PermissionsAtelier.fromJson(permsJson),
      estProprietaire: (m['est_proprietaire'] as int? ?? 0) == 1,
      derniereSynchroMs: (m['derniere_synchro_ms'] as int?) ?? 0,
      bienvenueVue: (m['bienvenue_vue'] as int? ?? 0) == 1,
    );
  }
}

/// Accès SQLite à la table singleton `etat_synchro`.
class EtatSynchroRepository {
  EtatSynchroRepository(this._db);

  final Database _db;

  Future<EtatSynchroLocal> lire() async {
    final rows = await _db.query('etat_synchro', where: 'id = 1');
    if (rows.isEmpty) return const EtatSynchroLocal();
    return EtatSynchroLocal.fromMap(rows.first);
  }

  Future<void> enregistrerMembre(MembreAtelier membre, {String? atelierNom}) async {
    await _db.insert(
      'etat_synchro',
      {
        'id': 1,
        'atelier_id': membre.atelierId,
        'atelier_nom': ?atelierNom,
        'user_uid': membre.uid,
        'user_email': membre.email,
        'user_nom': membre.nom,
        'role_preset': membre.rolePreset.id,
        'permissions_json': membre.permissions.toJson(),
        'est_proprietaire': membre.estProprietaire ? 1 : 0,
        'bienvenue_vue': 1,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> majPermissions(RolePreset preset, PermissionsAtelier permissions) => _db.update(
        'etat_synchro',
        {
          'role_preset': preset.id,
          'permissions_json': permissions.toJson(),
        },
        where: 'id = 1',
      );

  Future<void> marquerBienvenueVue() => _db.update(
        'etat_synchro',
        {'bienvenue_vue': 1},
        where: 'id = 1',
      );

  Future<void> majDerniereSynchro(int timestampMs) => _db.update(
        'etat_synchro',
        {'derniere_synchro_ms': timestampMs},
        where: 'id = 1',
      );

  Future<void> detacherAtelier() => _db.update(
        'etat_synchro',
        {
          'atelier_id': null,
          'atelier_nom': '',
          'role_preset': RolePreset.tailleur.id,
          'permissions_json': PermissionsAtelier.aucune.toJson(),
          'est_proprietaire': 0,
          'derniere_synchro_ms': 0,
        },
        where: 'id = 1',
      );

  Future<void> effacerTout() => _db.update(
        'etat_synchro',
        {
          'atelier_id': null,
          'atelier_nom': '',
          'user_uid': null,
          'user_email': '',
          'user_nom': '',
          'role_preset': RolePreset.chefAtelier.id,
          'permissions_json': '',
          'est_proprietaire': 0,
          'derniere_synchro_ms': 0,
        },
        where: 'id = 1',
      );
}
