import 'permissions.dart';

/// Membre rattaché à un atelier Tail Pro (chef d'atelier ou employé).
class MembreAtelier {
  const MembreAtelier({
    required this.uid,
    required this.atelierId,
    required this.nom,
    required this.email,
    required this.rolePreset,
    required this.permissions,
    this.actif = true,
    this.estProprietaire = false,
    this.appareilNom = '',
    this.rejointLe,
    this.ajoutePar,
  });

  final String uid;
  final String atelierId;
  final String nom;
  final String email;
  final RolePreset rolePreset;
  final PermissionsAtelier permissions;
  final bool actif;
  final bool estProprietaire;
  final String appareilNom;
  final DateTime? rejointLe;
  final String? ajoutePar;

  String get libelleRole => estProprietaire ? 'Chef d\'atelier' : rolePreset.libelle;

  MembreAtelier copyWith({
    String? nom,
    String? email,
    RolePreset? rolePreset,
    PermissionsAtelier? permissions,
    bool? actif,
    bool? estProprietaire,
    String? appareilNom,
    DateTime? rejointLe,
    String? ajoutePar,
  }) =>
      MembreAtelier(
        uid: uid,
        atelierId: atelierId,
        nom: nom ?? this.nom,
        email: email ?? this.email,
        rolePreset: rolePreset ?? this.rolePreset,
        permissions: permissions ?? this.permissions,
        actif: actif ?? this.actif,
        estProprietaire: estProprietaire ?? this.estProprietaire,
        appareilNom: appareilNom ?? this.appareilNom,
        rejointLe: rejointLe ?? this.rejointLe,
        ajoutePar: ajoutePar ?? this.ajoutePar,
      );

  Map<String, Object?> toMap() => {
        'uid': uid,
        'atelierId': atelierId,
        'nom': nom,
        'email': email,
        'rolePreset': rolePreset.id,
        'permissions': permissions.toMap(),
        'actif': actif,
        'estProprietaire': estProprietaire,
        'appareilNom': appareilNom,
        if (rejointLe != null) 'rejointLe': rejointLe!.millisecondsSinceEpoch,
        if (ajoutePar != null) 'ajoutePar': ajoutePar,
      };

  factory MembreAtelier.fromMap(
    Map<String, Object?> m, {
    required String uid,
    required String atelierId,
  }) {
    final rawPerms = m['permissions'];
    final permsMap = rawPerms is Map
        ? rawPerms.map((k, v) => MapEntry('$k', v as Object?))
        : null;
    final rawDate = m['rejointLe'];
    DateTime? rejointLe;
    if (rawDate is int) {
      rejointLe = DateTime.fromMillisecondsSinceEpoch(rawDate);
    } else if (rawDate is String) {
      rejointLe = DateTime.tryParse(rawDate);
    }
    return MembreAtelier(
      uid: uid,
      atelierId: atelierId,
      nom: (m['nom'] as String?) ?? '',
      email: (m['email'] as String?) ?? '',
      rolePreset: RolePreset.depuisId(m['rolePreset'] as String?),
      permissions: PermissionsAtelier.fromMap(permsMap),
      actif: m['actif'] != false,
      estProprietaire: m['estProprietaire'] == true,
      appareilNom: (m['appareilNom'] as String?) ?? '',
      rejointLe: rejointLe,
      ajoutePar: m['ajoutePar'] as String?,
    );
  }
}

/// Informations générales d'un atelier synchronisé.
class AtelierInfo {
  const AtelierInfo({
    required this.id,
    required this.nom,
    required this.ownerUid,
    this.telephone = '',
    this.logoStoragePath,
  });

  final String id;
  final String nom;
  final String ownerUid;
  final String telephone;
  final String? logoStoragePath;

  factory AtelierInfo.fromMap(String id, Map<String, Object?> m) => AtelierInfo(
        id: id,
        nom: (m['nom'] as String?) ?? 'Mon atelier',
        ownerUid: (m['ownerUid'] as String?) ?? '',
        telephone: (m['telephone'] as String?) ?? '',
        logoStoragePath: m['logoStoragePath'] as String?,
      );
}
