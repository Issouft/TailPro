import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../models/invitation_atelier.dart';
import '../models/membre_atelier.dart';
import '../models/permissions.dart';
import 'atelier_service.dart';
import 'auth_service.dart';
import 'qr_invitation.dart';
import 'sync_service.dart';

/// Vrai une fois Firebase initialisé dans `main.dart`. Reste faux dans les tests.
bool firebasePret = false;

/// Démarre Firebase (lit `android/app/google-services.json`) sans jamais bloquer l'application.
Future<bool> demarrerFirebase() async {
  try {
    await Firebase.initializeApp();
    await FirebaseAuth.instance.setLanguageCode('fr');
    try {
      await GoogleSignIn.instance.initialize();
    } catch (e) {
      debugPrint('GoogleSignIn.initialize : $e');
    }
    firebasePret = true;
    return true;
  } catch (e) {
    debugPrint('Firebase indisponible : $e');
    firebasePret = false;
    return false;
  }
}

/// Traduit les codes d'erreur Firebase Auth / Firestore en français lisible.
String _messageErreurFirebase(String code, {String? fallback}) => switch (code) {
      'invalid-email' => 'Adresse email invalide.',
      'user-disabled' => 'Ce compte a été désactivé.',
      'user-not-found' ||
      'wrong-password' ||
      'invalid-credential' =>
        'Email ou mot de passe incorrect.',
      'email-already-in-use' => 'Un compte existe déjà avec cette adresse email.',
      'weak-password' => 'Le mot de passe est trop faible (6 caractères minimum).',
      'too-many-requests' => 'Trop de tentatives. Réessayez dans quelques minutes.',
      'network-request-failed' || 'unavailable' => 'Pas de connexion Internet. Vérifiez votre réseau.',
      'permission-denied' => 'Vous n\'avez pas la permission d\'effectuer cette action.',
      _ => fallback ?? 'Erreur du service en ligne ($code).',
    };

// ============================================================================
// Authentification Firebase (Email/Mot de passe + Google Sign-In)
// ============================================================================

class FirebaseAuthService implements AuthService {
  FirebaseAuthService({FirebaseAuth? auth, FirebaseFirestore? db})
      : _auth = auth ?? FirebaseAuth.instance,
        _db = db ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _db;

  CompteCloud? _versCompte(User? u) {
    if (u == null) return null;
    return CompteCloud(
      uid: u.uid,
      email: u.email ?? '',
      nom: u.displayName ?? '',
      photoUrl: u.photoURL,
    );
  }

  void _enregistrerProfilEnArrierePlan(CompteCloud c) {
    final now = DateTime.now().millisecondsSinceEpoch;
    unawaited(
      _db
          .collection('users')
          .doc(c.uid)
          .set(
            {
              'nom': c.nomAffiche,
              'email': c.email,
              if (c.photoUrl != null) 'photoUrl': c.photoUrl,
              'maj': now,
            },
            SetOptions(merge: true),
          )
          .timeout(const Duration(seconds: 8))
          .catchError((Object e) {
            debugPrint('Mise à jour profil Firestore différée : $e');
          }),
    );
  }

  @override
  Stream<CompteCloud?> get etatConnexion => _auth.authStateChanges().map(_versCompte);

  @override
  CompteCloud? get utilisateurActuel => _versCompte(_auth.currentUser);

  @override
  Future<CompteCloud> connecterEmail({
    required String email,
    required String motDePasse,
  }) async {
    try {
      final cred = await _auth
          .signInWithEmailAndPassword(
            email: email.trim(),
            password: motDePasse,
          )
          .timeout(const Duration(seconds: 20));
      final compte = _versCompte(cred.user);
      if (compte == null) throw const AuthException('Connexion impossible.');
      _enregistrerProfilEnArrierePlan(compte);
      return compte;
    } on TimeoutException {
      throw const AuthException(
        'Le serveur ne répond pas. Vérifiez votre connexion Internet et réessayez.',
      );
    } on FirebaseAuthException catch (e) {
      throw AuthException(_messageErreurFirebase(e.code, fallback: e.message));
    } on FirebaseException catch (e) {
      throw AuthException(_messageErreurFirebase(e.code, fallback: e.message));
    }
  }

  @override
  Future<CompteCloud> inscrireEmail({
    required String nom,
    required String email,
    required String motDePasse,
  }) async {
    try {
      final cred = await _auth
          .createUserWithEmailAndPassword(
            email: email.trim(),
            password: motDePasse,
          )
          .timeout(const Duration(seconds: 20));
      final user = cred.user;
      if (user == null) throw const AuthException('Création de compte impossible.');
      try {
        await user.updateDisplayName(nom.trim()).timeout(const Duration(seconds: 5));
      } catch (e) {
        debugPrint('updateDisplayName ignoré : $e');
      }
      final compte = CompteCloud(
        uid: user.uid,
        email: user.email ?? email.trim(),
        nom: nom.trim(),
        photoUrl: user.photoURL,
      );
      _enregistrerProfilEnArrierePlan(compte);
      return compte;
    } on TimeoutException {
      throw const AuthException(
        'Le serveur ne répond pas. Vérifiez votre connexion Internet et réessayez.',
      );
    } on FirebaseAuthException catch (e) {
      throw AuthException(_messageErreurFirebase(e.code, fallback: e.message));
    } on FirebaseException catch (e) {
      throw AuthException(_messageErreurFirebase(e.code, fallback: e.message));
    }
  }

  @override
  Future<CompteCloud> connecterGoogle() async {
    try {
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) {
        throw const AuthException('Jeton Google introuvable. Réessayez.');
      }
      final credential = GoogleAuthProvider.credential(idToken: idToken);
      final userCred = await _auth
          .signInWithCredential(credential)
          .timeout(const Duration(seconds: 20));
      final compte = _versCompte(userCred.user);
      if (compte == null) throw const AuthException('Connexion Google annulée.');
      _enregistrerProfilEnArrierePlan(compte);
      return compte;
    } on TimeoutException {
      throw const AuthException(
        'Le serveur ne répond pas. Vérifiez votre connexion Internet et réessayez.',
      );
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw const AuthException('Connexion Google annulée.');
      }
      throw AuthException('Connexion Google impossible (${e.code.name}).');
    } on FirebaseAuthException catch (e) {
      throw AuthException(_messageErreurFirebase(e.code, fallback: e.message));
    } on FirebaseException catch (e) {
      throw AuthException(_messageErreurFirebase(e.code, fallback: e.message));
    }
  }

  @override
  Future<void> reinitialiserMotDePasse(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      throw AuthException(_messageErreurFirebase(e.code, fallback: e.message));
    }
  }

  @override
  Future<void> deconnecter() async {
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
    await _auth.signOut();
  }
}

// ============================================================================
// Gestion d'atelier, membres et invitations QR sur Cloud Firestore
// ============================================================================

class FirebaseAtelierService implements AtelierService {
  FirebaseAtelierService({FirebaseFirestore? db}) : _db = db ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _atelierDoc(String id) =>
      _db.collection('ateliers').doc(id);

  CollectionReference<Map<String, dynamic>> _membresCol(String atelierId) =>
      _atelierDoc(atelierId).collection('membres');

  CollectionReference<Map<String, dynamic>> _invitationsCol(String atelierId) =>
      _atelierDoc(atelierId).collection('invitations');

  Future<T> _essayer<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on AtelierException {
      rethrow;
    } on FirebaseException catch (e) {
      throw AtelierException(_messageErreurFirebase(e.code, fallback: e.message));
    }
  }

  @override
  Future<String?> atelierDeUtilisateur(String userUid) => _essayer(() async {
        final snap = await _db.collection('users').doc(userUid).get();
        final id = snap.data()?['atelierId'] as String?;
        return (id == null || id.isEmpty) ? null : id;
      });

  @override
  Future<({AtelierInfo atelier, MembreAtelier membre})> creerAtelier({
    required CompteCloud compte,
    required String nomAtelier,
    String telephone = '',
    String appareilNom = '',
  }) =>
      _essayer(() async {
        final now = DateTime.now().millisecondsSinceEpoch;
        final atelierRef = _db.collection('ateliers').doc();
        final atelierId = atelierRef.id;
        final nomPropre = nomAtelier.trim().isEmpty ? 'Mon atelier' : nomAtelier.trim();

        final atelier = AtelierInfo(
          id: atelierId,
          nom: nomPropre,
          ownerUid: compte.uid,
          telephone: telephone.trim(),
        );
        final membre = MembreAtelier(
          uid: compte.uid,
          atelierId: atelierId,
          nom: compte.nomAffiche,
          email: compte.email,
          rolePreset: RolePreset.chefAtelier,
          permissions: PermissionsAtelier.toutes,
          actif: true,
          estProprietaire: true,
          appareilNom: appareilNom,
          rejointLe: DateTime.fromMillisecondsSinceEpoch(now),
        );

        final batch = _db.batch();
        batch.set(atelierRef, {
          'nom': atelier.nom,
          'ownerUid': compte.uid,
          'telephone': atelier.telephone,
          'creeLe': now,
          'maj': now,
        });
        batch.set(_membresCol(atelierId).doc(compte.uid), {
          ...membre.toMap(),
          'maj': now,
        });
        batch.set(
          _db.collection('users').doc(compte.uid),
          {
            'nom': compte.nomAffiche,
            'email': compte.email,
            'atelierId': atelierId,
            'maj': now,
          },
          SetOptions(merge: true),
        );
        await batch.commit();
        return (atelier: atelier, membre: membre);
      });

  @override
  Future<AtelierInfo?> lireAtelier(String atelierId) => _essayer(() async {
        final snap = await _atelierDoc(atelierId).get();
        final data = snap.data();
        if (!snap.exists || data == null) return null;
        return AtelierInfo.fromMap(atelierId, data.cast<String, Object?>());
      });

  @override
  Stream<MembreAtelier?> ecouterMonMembre({
    required String atelierId,
    required String userUid,
  }) =>
      _membresCol(atelierId).doc(userUid).snapshots().map((snap) {
        final data = snap.data();
        if (!snap.exists || data == null) return null;
        final m = MembreAtelier.fromMap(
          data.cast<String, Object?>(),
          uid: userUid,
          atelierId: atelierId,
        );
        return m.actif ? m : null;
      });

  @override
  Stream<List<MembreAtelier>> ecouterMembres(String atelierId) =>
      _membresCol(atelierId).snapshots().map((qs) {
        final liste = qs.docs
            .map((d) => MembreAtelier.fromMap(
                  d.data().cast<String, Object?>(),
                  uid: d.id,
                  atelierId: atelierId,
                ))
            .toList()
          ..sort((a, b) {
            if (a.estProprietaire != b.estProprietaire) return a.estProprietaire ? -1 : 1;
            return a.nom.toLowerCase().compareTo(b.nom.toLowerCase());
          });
        return liste;
      });

  @override
  Stream<List<InvitationAtelier>> ecouterInvitations(String atelierId) =>
      _invitationsCol(atelierId).snapshots().map((qs) {
        final liste = qs.docs
            .map((d) => InvitationAtelier.fromMap(d.id, d.data().cast<String, Object?>()))
            .where((i) => !i.revoquee)
            .toList()
          ..sort((a, b) => b.creeLe.compareTo(a.creeLe));
        return liste;
      });

  @override
  Future<InvitationCreee> creerInvitation({
    required String atelierId,
    required String atelierNom,
    required String creeParUid,
    required RolePreset rolePreset,
    required PermissionsAtelier permissions,
    required Duration validite,
    int maxUtilisations = 1,
  }) =>
      _essayer(() async {
        final docRef = _invitationsCol(atelierId).doc();
        final token = QrInvitation.genererToken();
        final maintenant = DateTime.now();
        final invitation = InvitationAtelier(
          id: docRef.id,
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
        await docRef.set(invitation.toMap());
        return InvitationCreee(
          invitation: invitation,
          tokenClair: token,
          qrData: QrInvitation.coder(
            atelierId: atelierId,
            inviteId: docRef.id,
            token: token,
          ),
        );
      });

  @override
  Future<InvitationAtelier> verifierInvitation(DonneesQrInvitation donnees) => _essayer(() async {
        final snap = await _invitationsCol(donnees.atelierId).doc(donnees.inviteId).get();
        final data = snap.data();
        if (!snap.exists || data == null) {
          throw const AtelierException('Invitation introuvable.');
        }
        final inv = InvitationAtelier.fromMap(snap.id, data.cast<String, Object?>());
        if (inv.revoquee) {
          throw const AtelierException('Cette invitation a été révoquée.');
        }
        if (inv.estExpiree()) {
          throw const AtelierException(
            'Ce QR code a expiré. Demandez-en un nouveau au chef d\'atelier.',
          );
        }
        if (inv.estEpuisee()) {
          throw const AtelierException('Ce QR code a déjà été utilisé.');
        }
        if (!QrInvitation.verifierToken(donnees.token, inv.tokenHash)) {
          throw const AtelierException('QR code invalide ou altéré.');
        }
        return inv;
      });

  @override
  Future<({AtelierInfo atelier, MembreAtelier membre})> rejoindreAtelier({
    required CompteCloud compte,
    required DonneesQrInvitation donnees,
    String appareilNom = '',
  }) =>
      _essayer(() async {
        final inv = await verifierInvitation(donnees);
        final now = DateTime.now().millisecondsSinceEpoch;
        final membre = MembreAtelier(
          uid: compte.uid,
          atelierId: donnees.atelierId,
          nom: compte.nomAffiche,
          email: compte.email,
          rolePreset: inv.rolePreset,
          permissions: inv.permissions,
          actif: true,
          estProprietaire: false,
          appareilNom: appareilNom,
          rejointLe: DateTime.fromMillisecondsSinceEpoch(now),
          ajoutePar: inv.creePar,
        );

        final batch = _db.batch();
        batch.set(_membresCol(donnees.atelierId).doc(compte.uid), {
          ...membre.toMap(),
          'invitationId': inv.id,
          'tokenHash': QrInvitation.hasherToken(donnees.token),
          'maj': now,
        });
        batch.update(_invitationsCol(donnees.atelierId).doc(inv.id), {
          'utilisations': inv.utilisations + 1,
        });
        batch.set(
          _db.collection('users').doc(compte.uid),
          {
            'nom': compte.nomAffiche,
            'email': compte.email,
            'atelierId': donnees.atelierId,
            'maj': now,
          },
          SetOptions(merge: true),
        );
        await batch.commit();

        final atelier = await lireAtelier(donnees.atelierId) ??
            AtelierInfo(id: donnees.atelierId, nom: inv.atelierNom, ownerUid: inv.creePar);
        return (atelier: atelier, membre: membre);
      });

  @override
  Future<void> modifierPermissions({
    required String atelierId,
    required String memberUid,
    required RolePreset rolePreset,
    required PermissionsAtelier permissions,
  }) =>
      _essayer(() async {
        await _membresCol(atelierId).doc(memberUid).update({
          'rolePreset': rolePreset.id,
          'permissions': permissions.toMap(),
          'maj': DateTime.now().millisecondsSinceEpoch,
        });
      });

  @override
  Future<void> revoquerMembre({
    required String atelierId,
    required String memberUid,
  }) =>
      _essayer(() async {
        await _membresCol(atelierId).doc(memberUid).update({
          'actif': false,
          'maj': DateTime.now().millisecondsSinceEpoch,
        });
      });

  @override
  Future<void> revoquerInvitation({
    required String atelierId,
    required String inviteId,
  }) =>
      _essayer(() async {
        await _invitationsCol(atelierId).doc(inviteId).update({'revoquee': true});
      });

  @override
  Future<void> quitterAtelier({
    required String atelierId,
    required String userUid,
  }) =>
      _essayer(() async {
        final batch = _db.batch();
        batch.delete(_membresCol(atelierId).doc(userUid));
        batch.update(_db.collection('users').doc(userUid), {
          'atelierId': null,
          'maj': DateTime.now().millisecondsSinceEpoch,
        });
        await batch.commit();
      });
}

// ============================================================================
// Synchronisation bidirectionnelle SQLite <-> Cloud Firestore
// ============================================================================

class FirestoreSyncBackend implements SyncBackend {
  FirestoreSyncBackend({FirebaseFirestore? db}) : _db = db ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  @override
  Future<void> envoyerLot(String atelierId, List<DocumentDistant> documents) async {
    const tailleMaxBatch = 400;
    for (var i = 0; i < documents.length; i += tailleMaxBatch) {
      final tranche = documents.sublist(
        i,
        (i + tailleMaxBatch > documents.length) ? documents.length : i + tailleMaxBatch,
      );
      final batch = _db.batch();
      for (final doc in tranche) {
        final ref = _db.collection('ateliers').doc(atelierId).collection(doc.table).doc(doc.uid);
        final payload = <String, Object?>{
          'uid': doc.uid,
          'maj': doc.maj,
          'supprime': doc.supprime,
          if (!doc.supprime) ...doc.champs,
        };
        batch.set(ref, payload, SetOptions(merge: true));
      }
      await batch.commit();
    }
  }

  @override
  Future<List<DocumentDistant>> lireDepuis(String atelierId, int depuisMs) async {
    final resultats = <DocumentDistant>[];
    final atelierRef = _db.collection('ateliers').doc(atelierId);

    for (final table in SyncService.ordreTables) {
      final qs = await atelierRef
          .collection(table)
          .where('maj', isGreaterThanOrEqualTo: depuisMs)
          .get();
      for (final d in qs.docs) {
        final data = d.data().cast<String, Object?>();
        final maj = (data['maj'] as int?) ?? 0;
        final supprime = data['supprime'] == true;
        resultats.add(DocumentDistant(
          table: table,
          uid: d.id,
          maj: maj,
          supprime: supprime,
          champs: data,
        ));
      }
    }
    return resultats;
  }
}
