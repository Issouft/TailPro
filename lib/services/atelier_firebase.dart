import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import 'atelier_en_ligne.dart';

/// Vrai une fois Firebase démarré (main.dart). Faux dans les tests.
bool firebasePret = false;

/// Démarre Firebase sans jamais bloquer l'appli : en cas d'échec, Tail Pro
/// marche comme avant, seulement sur ce téléphone.
Future<void> demarrerFirebase() async {
  try {
    await Firebase.initializeApp(); // lit android/app/google-services.json
    await FirebaseAuth.instance.setLanguageCode('fr'); // e-mails envoyés en français
    firebasePret = true;
  } catch (e) {
    debugPrint('Firebase indisponible : $e');
  }
}

/// Données dans Firestore (règles : firestore.rules à la racine du projet) :
/// - ateliers/{atelierId} : nom, proprietaire (uid du patron), creeLe ;
/// - membres/{uid} : atelierId, role, nom, rejointLe, invitation (code utilisé) ;
/// - invitations/{code} : atelierId, nomAtelier, role, creePar, expire.
/// Un téléphone (un compte Firebase) appartient à un seul atelier.
class AtelierFirebase implements ServiceAtelier {
  AtelierFirebase({FirebaseAuth? auth, FirebaseFirestore? db})
      : _auth = auth ?? FirebaseAuth.instance,
        _db = db ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _membre(String uid) => _db.doc('membres/$uid');
  DocumentReference<Map<String, dynamic>> _atelier(String id) => _db.doc('ateliers/$id');
  DocumentReference<Map<String, dynamic>> _invitation(String code) =>
      _db.doc('invitations/$code');

  @override
  bool get disponible => true;

  /// Les employés entrent sans e-mail (compte anonyme) ; le patron, avec son e-mail.
  @override
  bool get telephoneEmploye => _auth.currentUser?.isAnonymous ?? false;

  /// Lance [action] en traduisant les erreurs Firebase en messages lisibles.
  Future<T> _essayer<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on ErreurAtelier {
      rethrow;
    } on FirebaseException catch (e) {
      debugPrint('Firebase [${e.plugin}/${e.code}] ${e.message}');
      final message = messageErreurFirebase(e.code);
      // Erreur non prévue : on montre le détail, pour pouvoir la comprendre.
      if (message.startsWith('Erreur du service en ligne')) {
        throw ErreurAtelier('$message\n${e.plugin} : ${e.message ?? 'sans détail'}');
      }
      throw ErreurAtelier(message);
    }
  }

  @override
  Future<EtatAtelier?> etatActuel() => _essayer(() async {
        final u = _auth.currentUser;
        if (u == null) return null;
        final m = await _membre(u.uid).get();
        if (!m.exists) {
          // Employé retiré de l'atelier par le patron : on libère le téléphone.
          if (u.isAnonymous) await _auth.signOut();
          return null;
        }
        return _lireEtat(u, m.data()!);
      });

  Future<EtatAtelier> _lireEtat(User u, Map<String, dynamic> membre) async {
    final atelierId = membre['atelierId'] as String;
    final atelier = await _atelier(atelierId).get();
    return EtatAtelier(
      atelierId: atelierId,
      nomAtelier: atelier.data()?['nom'] as String? ?? 'Atelier',
      role: membre['role'] as String? ?? roleEmployeAtelier,
      nom: membre['nom'] as String? ?? '',
      email: u.email,
    );
  }

  @override
  Future<EtatAtelier> creerAtelier({
    required String nomAtelier,
    required String nom,
    required String email,
    required String motDePasse,
  }) =>
      _essayer(() async {
        final cred = await _auth.createUserWithEmailAndPassword(
          email: email.trim(),
          password: motDePasse,
        );
        final u = cred.user!;
        try {
          final atelier = _db.collection('ateliers').doc();
          final lot = _db.batch()
            ..set(atelier, {
              'nom': nomAtelier.trim(),
              'proprietaire': u.uid,
              'creeLe': FieldValue.serverTimestamp(),
            })
            ..set(_membre(u.uid), {
              'atelierId': atelier.id,
              'role': roleAdminAtelier,
              'nom': nom.trim(),
              'rejointLe': FieldValue.serverTimestamp(),
            });
          await lot.commit();
          return EtatAtelier(
            atelierId: atelier.id,
            nomAtelier: nomAtelier.trim(),
            role: roleAdminAtelier,
            nom: nom.trim(),
            email: u.email,
          );
        } catch (_) {
          // Compte créé mais atelier non enregistré : on efface le compte pour
          // pouvoir recommencer avec le même e-mail.
          await u.delete().catchError((_) {});
          rethrow;
        }
      });

  @override
  Future<EtatAtelier> connecterPatron({required String email, required String motDePasse}) =>
      _essayer(() async {
        final cred = await _auth.signInWithEmailAndPassword(
          email: email.trim(),
          password: motDePasse,
        );
        final u = cred.user!;
        final m = await _membre(u.uid).get();
        if (!m.exists) {
          await _auth.signOut();
          throw const ErreurAtelier('Ce compte n\'a pas d\'atelier. Utilisez « Créer l\'atelier ».');
        }
        return _lireEtat(u, m.data()!);
      });

  @override
  Future<void> motDePasseOublie(String email) =>
      _essayer(() => _auth.sendPasswordResetEmail(email: email.trim()));

  @override
  Future<EtatAtelier> rejoindre({required String code, required String nom}) =>
      _essayer(() async {
        final c = normaliserCode(code);
        final dejaConnecte = _auth.currentUser != null;
        final u = _auth.currentUser ?? (await _auth.signInAnonymously()).user!;
        try {
          final inv = await _invitation(c).get(const GetOptions(source: Source.server));
          final data = inv.data();
          if (data == null) {
            throw const ErreurAtelier('Code inconnu ou déjà utilisé. Demandez un nouveau code au patron.');
          }
          final expire = (data['expire'] as Timestamp).toDate();
          if (!expire.isAfter(DateTime.now())) {
            throw const ErreurAtelier('Ce code a expiré. Demandez un nouveau code au patron.');
          }
          final lot = _db.batch()
            ..set(_membre(u.uid), {
              'atelierId': data['atelierId'],
              'role': data['role'],
              'nom': nom.trim(),
              'invitation': c,
              'rejointLe': FieldValue.serverTimestamp(),
            })
            ..delete(_invitation(c)); // usage unique
          await lot.commit();
          return EtatAtelier(
            atelierId: data['atelierId'] as String,
            nomAtelier: data['nomAtelier'] as String? ?? 'Atelier',
            role: data['role'] as String,
            nom: nom.trim(),
          );
        } catch (_) {
          if (!dejaConnecte) await _auth.signOut();
          rethrow;
        }
      });

  @override
  Future<List<MembreAtelier>> membres(String atelierId) => _essayer(() async {
        final q = await _db.collection('membres').where('atelierId', isEqualTo: atelierId).get();
        final liste = [
          for (final d in q.docs)
            MembreAtelier(
              uid: d.id,
              nom: d.data()['nom'] as String? ?? '',
              role: d.data()['role'] as String? ?? roleEmployeAtelier,
              rejointLe: (d.data()['rejointLe'] as Timestamp?)?.toDate(),
            ),
        ];
        // Le patron d'abord, puis par ordre d'arrivée.
        liste.sort((a, b) {
          if (a.estAdmin != b.estAdmin) return a.estAdmin ? -1 : 1;
          return (a.rejointLe ?? DateTime(3000)).compareTo(b.rejointLe ?? DateTime(3000));
        });
        return liste;
      });

  @override
  Future<List<InvitationAtelier>> invitations(String atelierId) => _essayer(() async {
        final q =
            await _db.collection('invitations').where('atelierId', isEqualTo: atelierId).get();
        return [
          for (final d in q.docs)
            InvitationAtelier(code: d.id, expire: (d.data()['expire'] as Timestamp).toDate()),
        ]..sort((a, b) => b.expire.compareTo(a.expire));
      });

  @override
  Future<InvitationAtelier> inviter(EtatAtelier atelier) => _essayer(() async {
        final code = genererCode();
        final expire = DateTime.now().add(dureeInvitation);
        await _invitation(code).set({
          'atelierId': atelier.atelierId,
          'nomAtelier': atelier.nomAtelier,
          'role': roleEmployeAtelier,
          'creePar': _auth.currentUser!.uid,
          'expire': Timestamp.fromDate(expire),
        });
        return InvitationAtelier(code: code, expire: expire);
      });

  @override
  Future<void> annulerInvitation(String code) => _essayer(() => _invitation(code).delete());

  @override
  Future<void> retirerMembre(String uid) => _essayer(() => _membre(uid).delete());

  @override
  Future<void> quitter() => _essayer(() async {
        final u = _auth.currentUser;
        if (u == null) return;
        if (u.isAnonymous) {
          // L'employé se retire lui-même ; le compte anonyme ne sert plus à rien.
          await _membre(u.uid).delete();
          await u.delete().catchError((_) => _auth.signOut());
        } else {
          await _auth.signOut();
        }
      });
}
