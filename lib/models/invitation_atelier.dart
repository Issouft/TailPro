import 'permissions.dart';

/// Invitation temporaire générée par un chef d'atelier (encodée en QR code).
class InvitationAtelier {
  const InvitationAtelier({
    required this.id,
    required this.atelierId,
    required this.atelierNom,
    required this.tokenHash,
    required this.rolePreset,
    required this.permissions,
    required this.creePar,
    required this.creeLe,
    required this.expireLe,
    this.maxUtilisations = 1,
    this.utilisations = 0,
    this.revoquee = false,
  });

  final String id;
  final String atelierId;
  final String atelierNom;
  final String tokenHash;
  final RolePreset rolePreset;
  final PermissionsAtelier permissions;
  final String creePar;
  final DateTime creeLe;
  final DateTime expireLe;
  final int maxUtilisations;
  final int utilisations;
  final bool revoquee;

  bool estExpiree([DateTime? maintenant]) =>
      (maintenant ?? DateTime.now()).isAfter(expireLe);

  bool estEpuisee() => utilisations >= maxUtilisations;

  bool estValide([DateTime? maintenant]) =>
      !revoquee && !estExpiree(maintenant) && !estEpuisee();

  Map<String, Object?> toMap() => {
        'atelierId': atelierId,
        'atelierNom': atelierNom,
        'tokenHash': tokenHash,
        'rolePreset': rolePreset.id,
        'permissions': permissions.toMap(),
        'creePar': creePar,
        'creeLe': creeLe.millisecondsSinceEpoch,
        'expireLe': expireLe.millisecondsSinceEpoch,
        'maxUtilisations': maxUtilisations,
        'utilisations': utilisations,
        'revoquee': revoquee,
      };

  factory InvitationAtelier.fromMap(String id, Map<String, Object?> m) {
    final rawPerms = m['permissions'];
    final permsMap = rawPerms is Map
        ? rawPerms.map((k, v) => MapEntry('$k', v as Object?))
        : null;
    return InvitationAtelier(
      id: id,
      atelierId: (m['atelierId'] as String?) ?? '',
      atelierNom: (m['atelierNom'] as String?) ?? 'Atelier Tail Pro',
      tokenHash: (m['tokenHash'] as String?) ?? '',
      rolePreset: RolePreset.depuisId(m['rolePreset'] as String?),
      permissions: PermissionsAtelier.fromMap(permsMap),
      creePar: (m['creePar'] as String?) ?? '',
      creeLe: DateTime.fromMillisecondsSinceEpoch((m['creeLe'] as int?) ?? 0),
      expireLe: DateTime.fromMillisecondsSinceEpoch((m['expireLe'] as int?) ?? 0),
      maxUtilisations: (m['maxUtilisations'] as int?) ?? 1,
      utilisations: (m['utilisations'] as int?) ?? 0,
      revoquee: m['revoquee'] == true,
    );
  }
}

/// Résultat de la création d'une invitation : contient le token secret en clair
/// (affiché uniquement dans le QR code, jamais stocké en clair côté serveur).
class InvitationCreee {
  const InvitationCreee({
    required this.invitation,
    required this.tokenClair,
    required this.qrData,
  });

  final InvitationAtelier invitation;
  final String tokenClair;
  final String qrData;
}
