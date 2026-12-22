import 'dart:async';

import '../models/invitation_atelier.dart';
import '../models/membre_atelier.dart';
import '../models/permissions.dart';
import 'auth_service.dart';
import 'qr_invitation.dart';

/// Exception métier liée à la gestion d'atelier ou aux invitations QR.
class AtelierException implements Exception {
  const AtelierException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Contrat backend pour la gestion de l'atelier, des membres et des invitations QR.
abstract class AtelierService {
  /// Retourne l'identifiant d'atelier rattaché à [userUid], ou null.
  Future<String?> atelierDeUtilisateur(String userUid);

  /// Crée un nouvel atelier dont [compte] est le Chef d'atelier (propriétaire).
  Future<({AtelierInfo atelier, MembreAtelier membre})> creerAtelier({
    required CompteCloud compte,
    required String nomAtelier,
    String telephone = '',
    String appareilNom = '',
  });

  /// Lit les informations générales de l'atelier.
  Future<AtelierInfo?> lireAtelier(String atelierId);

  /// Écoute en temps réel le profil et les permissions du membre connecté.
  /// Émet null si le membre a été supprimé ou révoqué (`actif == false`).
  Stream<MembreAtelier?> ecouterMonMembre({
    required String atelierId,
    required String userUid,
  });

  /// Écoute la liste de tous les membres de l'atelier.
  Stream<List<MembreAtelier>> ecouterMembres(String atelierId);

  /// Écoute les invitations actives de l'atelier.
  Stream<List<InvitationAtelier>> ecouterInvitations(String atelierId);

  /// Génère une invitation sécurisée (hashée) et son QR code associé.
  Future<InvitationCreee> creerInvitation({
    required String atelierId,
    required String atelierNom,
    required String creeParUid,
    required RolePreset rolePreset,
    required PermissionsAtelier permissions,
    required Duration validite,
    int maxUtilisations = 1,
  });

  /// Vérifie un QR code scanné avant confirmation par l'employé.
  Future<InvitationAtelier> verifierInvitation(DonneesQrInvitation donnees);

  /// Rattache [compte] à l'atelier via l'invitation validée.
  Future<({AtelierInfo atelier, MembreAtelier membre})> rejoindreAtelier({
    required CompteCloud compte,
    required DonneesQrInvitation donnees,
    String appareilNom = '',
  });

  /// Met à jour le rôle et les permissions d'un membre existant.
  Future<void> modifierPermissions({
    required String atelierId,
    required String memberUid,
    required RolePreset rolePreset,
    required PermissionsAtelier permissions,
  });

  /// Révoque immédiatement l'accès d'un membre à l'atelier.
  Future<void> revoquerMembre({
    required String atelierId,
    required String memberUid,
  });

  /// Révoque une invitation QR encore active.
  Future<void> revoquerInvitation({
    required String atelierId,
    required String inviteId,
  });

  /// Permet à un employé de quitter volontairement l'atelier.
  Future<void> quitterAtelier({
    required String atelierId,
    required String userUid,
  });
}

/// Implémentation mémoire complète (pour les tests unitaires, tests widgets
/// et prévisualisation hors-ligne sans projet Firebase configuré).
class AtelierServiceMemoire implements AtelierService {
  final Map<String, AtelierInfo> _ateliers = {};
  final Map<String, String> _userToAtelier = {};
  final Map<String, Map<String, MembreAtelier>> _membres = {};
  final Map<String, Map<String, InvitationAtelier>> _invitations = {};
  final _changements = StreamController<void>.broadcast();
  int _seq = 1;

  void _notifier() {
    if (!_changements.isClosed) _changements.add(null);
  }

  @override
  Future<String?> atelierDeUtilisateur(String userUid) async => _userToAtelier[userUid];

  @override
  Future<({AtelierInfo atelier, MembreAtelier membre})> creerAtelier({
    required CompteCloud compte,
    required String nomAtelier,
    String telephone = '',
    String appareilNom = '',
  }) async {
    final id = 'atelier-${_seq++}';
    final atelier = AtelierInfo(
      id: id,
      nom: nomAtelier.trim().isEmpty ? 'Mon atelier' : nomAtelier.trim(),
      ownerUid: compte.uid,
      telephone: telephone.trim(),
    );
    final membre = MembreAtelier(
      uid: compte.uid,
      atelierId: id,
      nom: compte.nomAffiche,
      email: compte.email,
      rolePreset: RolePreset.chefAtelier,
      permissions: PermissionsAtelier.toutes,
      actif: true,
      estProprietaire: true,
      appareilNom: appareilNom,
      rejointLe: DateTime.now(),
    );
    _ateliers[id] = atelier;
    _membres[id] = {compte.uid: membre};
    _invitations[id] = {};
    _userToAtelier[compte.uid] = id;
    _notifier();
    return (atelier: atelier, membre: membre);
  }

  @override
  Future<AtelierInfo?> lireAtelier(String atelierId) async => _ateliers[atelierId];

  @override
  Stream<MembreAtelier?> ecouterMonMembre({
    required String atelierId,
    required String userUid,
  }) async* {
    MembreAtelier? courant() {
      final m = _membres[atelierId]?[userUid];
      return (m != null && m.actif) ? m : null;
    }

    yield courant();
    await for (final _ in _changements.stream) {
      yield courant();
    }
  }

  @override
  Stream<List<MembreAtelier>> ecouterMembres(String atelierId) async* {
    List<MembreAtelier> courant() {
      final liste = (_membres[atelierId]?.values ?? const <MembreAtelier>[]).toList()
        ..sort((a, b) {
          if (a.estProprietaire != b.estProprietaire) return a.estProprietaire ? -1 : 1;
          return a.nom.toLowerCase().compareTo(b.nom.toLowerCase());
        });
      return liste;
    }

    yield courant();
    await for (final _ in _changements.stream) {
      yield courant();
    }
  }

  @override
  Stream<List<InvitationAtelier>> ecouterInvitations(String atelierId) async* {
    List<InvitationAtelier> courant() =>
        (_invitations[atelierId]?.values ?? const <InvitationAtelier>[])
            .where((i) => !i.revoquee)
            .toList()
          ..sort((a, b) => b.creeLe.compareTo(a.creeLe));

    yield courant();
    await for (final _ in _changements.stream) {
      yield courant();
    }
  }

  @override
  Future<InvitationCreee> creerInvitation({
    required String atelierId,
    required String atelierNom,
    required String creeParUid,
    required RolePreset rolePreset,
    required PermissionsAtelier permissions,
    required Duration validite,
    int maxUtilisations = 1,
  }) async {
    final inviteId = 'inv-${_seq++}';
    final token = QrInvitation.genererToken();
    final maintenant = DateTime.now();
    final invitation = InvitationAtelier(
      id: inviteId,
      atelierId: atelierId,
      atelierNom: atelierNom,
      tokenHash: QrInvitation.hasherToken(token),
      rolePreset: rolePreset,
      permissions: permissions,
      creePar: creeParUid,
      creeLe: maintenant,
      expireLe: maintenant.add(validite),
      maxUtilisations: maxUtilisations,
    );
    _invitations.putIfAbsent(atelierId, () => {})[inviteId] = invitation;
    _notifier();
    return InvitationCreee(
      invitation: invitation,
      tokenClair: token,
      qrData: QrInvitation.coder(atelierId: atelierId, inviteId: inviteId, token: token),
    );
  }

  @override
  Future<InvitationAtelier> verifierInvitation(DonneesQrInvitation donnees) async {
    final inv = _invitations[donnees.atelierId]?[donnees.inviteId];
    if (inv == null) {
      throw const AtelierException('Invitation introuvable.');
    }
    if (inv.revoquee) {
      throw const AtelierException('Cette invitation a été révoquée.');
    }
    if (inv.estExpiree()) {
      throw const AtelierException('Ce QR code a expiré. Demandez-en un nouveau au chef d\'atelier.');
    }
    if (inv.estEpuisee()) {
      throw const AtelierException('Ce QR code a déjà été utilisé.');
    }
    if (!QrInvitation.verifierToken(donnees.token, inv.tokenHash)) {
      throw const AtelierException('QR code invalide ou altéré.');
    }
    return inv;
  }

  @override
  Future<({AtelierInfo atelier, MembreAtelier membre})> rejoindreAtelier({
    required CompteCloud compte,
    required DonneesQrInvitation donnees,
    String appareilNom = '',
  }) async {
    final inv = await verifierInvitation(donnees);
    final atelier = _ateliers[donnees.atelierId];
    if (atelier == null) {
      throw const AtelierException('Atelier introuvable.');
    }
    final membre = MembreAtelier(
      uid: compte.uid,
      atelierId: atelier.id,
      nom: compte.nomAffiche,
      email: compte.email,
      rolePreset: inv.rolePreset,
      permissions: inv.permissions,
      actif: true,
      estProprietaire: false,
      appareilNom: appareilNom,
      rejointLe: DateTime.now(),
      ajoutePar: inv.creePar,
    );
    _membres.putIfAbsent(atelier.id, () => {})[compte.uid] = membre;
    _userToAtelier[compte.uid] = atelier.id;
    _invitations[atelier.id]![inv.id] = InvitationAtelier(
      id: inv.id,
      atelierId: inv.atelierId,
      atelierNom: inv.atelierNom,
      tokenHash: inv.tokenHash,
      rolePreset: inv.rolePreset,
      permissions: inv.permissions,
      creePar: inv.creePar,
      creeLe: inv.creeLe,
      expireLe: inv.expireLe,
      maxUtilisations: inv.maxUtilisations,
      utilisations: inv.utilisations + 1,
      revoquee: inv.revoquee,
    );
    _notifier();
    return (atelier: atelier, membre: membre);
  }

  @override
  Future<void> modifierPermissions({
    required String atelierId,
    required String memberUid,
    required RolePreset rolePreset,
    required PermissionsAtelier permissions,
  }) async {
    final m = _membres[atelierId]?[memberUid];
    if (m == null) throw const AtelierException('Membre introuvable.');
    if (m.estProprietaire) {
      throw const AtelierException('Impossible de modifier les droits du chef d\'atelier.');
    }
    _membres[atelierId]![memberUid] = m.copyWith(
      rolePreset: rolePreset,
      permissions: permissions,
    );
    _notifier();
  }

  @override
  Future<void> revoquerMembre({
    required String atelierId,
    required String memberUid,
  }) async {
    final m = _membres[atelierId]?[memberUid];
    if (m == null) return;
    if (m.estProprietaire) {
      throw const AtelierException('Impossible de révoquer le chef d\'atelier.');
    }
    _membres[atelierId]![memberUid] = m.copyWith(actif: false);
    if (_userToAtelier[memberUid] == atelierId) {
      _userToAtelier.remove(memberUid);
    }
    _notifier();
  }

  @override
  Future<void> revoquerInvitation({
    required String atelierId,
    required String inviteId,
  }) async {
    final inv = _invitations[atelierId]?[inviteId];
    if (inv == null) return;
    _invitations[atelierId]![inviteId] = InvitationAtelier(
      id: inv.id,
      atelierId: inv.atelierId,
      atelierNom: inv.atelierNom,
      tokenHash: inv.tokenHash,
      rolePreset: inv.rolePreset,
      permissions: inv.permissions,
      creePar: inv.creePar,
      creeLe: inv.creeLe,
      expireLe: inv.expireLe,
      maxUtilisations: inv.maxUtilisations,
      utilisations: inv.utilisations,
      revoquee: true,
    );
    _notifier();
  }

  @override
  Future<void> quitterAtelier({
    required String atelierId,
    required String userUid,
  }) async {
    final m = _membres[atelierId]?[userUid];
    if (m != null && m.estProprietaire) {
      throw const AtelierException('Le chef d\'atelier ne peut pas quitter son propre atelier.');
    }
    _membres[atelierId]?.remove(userUid);
    if (_userToAtelier[userUid] == atelierId) {
      _userToAtelier.remove(userUid);
    }
    _notifier();
  }

  void dispose() => _changements.close();
}
