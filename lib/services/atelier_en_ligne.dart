import 'dart:math';

/// Atelier en ligne (synchro, étape 2) : comptes de l'atelier.
///
/// Le patron crée l'atelier avec son e-mail et un mot de passe ; il peut s'y
/// reconnecter depuis un autre téléphone. Chaque employé rejoint l'atelier avec
/// un code d'invitation à usage unique, sans e-mail. Un téléphone entré par une
/// invitation reste « employé », quel que soit le compte PIN utilisé dessus.
///
/// Le code PIN reste local : il choisit qui utilise le téléphone, pas l'atelier.

const roleAdminAtelier = 'admin';
const roleEmployeAtelier = 'employe';

/// Ce téléphone fait partie d'un atelier en ligne.
class EtatAtelier {
  const EtatAtelier({
    required this.atelierId,
    required this.nomAtelier,
    required this.role,
    required this.nom,
    this.email,
  });

  final String atelierId;
  final String nomAtelier;
  final String role;

  /// Nom de la personne, tel que les autres membres le voient.
  final String nom;

  /// E-mail du patron (null pour un employé).
  final String? email;

  bool get estAdmin => role == roleAdminAtelier;
}

class MembreAtelier {
  const MembreAtelier({
    required this.uid,
    required this.nom,
    required this.role,
    this.rejointLe,
  });

  final String uid;
  final String nom;
  final String role;
  final DateTime? rejointLe;

  bool get estAdmin => role == roleAdminAtelier;
  String get libelleRole => estAdmin ? 'Patron (administrateur)' : 'Employé';
}

class InvitationAtelier {
  const InvitationAtelier({required this.code, required this.expire});

  final String code;
  final DateTime expire;

  bool expiree(DateTime maintenant) => !expire.isAfter(maintenant);
}

/// Erreur à montrer telle quelle à l'utilisateur.
class ErreurAtelier implements Exception {
  const ErreurAtelier(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract class ServiceAtelier {
  /// Faux si Firebase n'a pas pu démarrer (ou dans les tests).
  bool get disponible;

  /// Vrai si ce téléphone est entré dans un atelier par une invitation
  /// d'employé. Réponse immédiate, même sans Internet.
  bool get telephoneEmploye;

  /// Atelier de ce téléphone (null : aucun).
  Future<EtatAtelier?> etatActuel();

  Future<EtatAtelier> creerAtelier({
    required String nomAtelier,
    required String nom,
    required String email,
    required String motDePasse,
  });

  Future<EtatAtelier> connecterPatron({required String email, required String motDePasse});

  Future<void> motDePasseOublie(String email);

  Future<EtatAtelier> rejoindre({required String code, required String nom});

  Future<List<MembreAtelier>> membres(String atelierId);

  Future<List<InvitationAtelier>> invitations(String atelierId);

  /// Nouveau code d'invitation pour un employé, valable [dureeInvitation].
  Future<InvitationAtelier> inviter(EtatAtelier atelier);

  Future<void> annulerInvitation(String code);

  Future<void> retirerMembre(String uid);

  /// Employé : quitte l'atelier. Patron : se déconnecte de ce téléphone.
  Future<void> quitter();
}

const dureeInvitation = Duration(hours: 48);

/// Quand Firebase n'est pas là : aucun atelier, rien n'est possible.
class AtelierIndisponible implements ServiceAtelier {
  const AtelierIndisponible();

  static const _erreur = ErreurAtelier('Le service en ligne n\'a pas pu démarrer.');

  @override
  bool get disponible => false;
  @override
  bool get telephoneEmploye => false;
  @override
  Future<EtatAtelier?> etatActuel() async => null;
  @override
  Future<EtatAtelier> creerAtelier({
    required String nomAtelier,
    required String nom,
    required String email,
    required String motDePasse,
  }) =>
      throw _erreur;
  @override
  Future<EtatAtelier> connecterPatron({required String email, required String motDePasse}) =>
      throw _erreur;
  @override
  Future<void> motDePasseOublie(String email) => throw _erreur;
  @override
  Future<EtatAtelier> rejoindre({required String code, required String nom}) => throw _erreur;
  @override
  Future<List<MembreAtelier>> membres(String atelierId) async => const [];
  @override
  Future<List<InvitationAtelier>> invitations(String atelierId) async => const [];
  @override
  Future<InvitationAtelier> inviter(EtatAtelier atelier) => throw _erreur;
  @override
  Future<void> annulerInvitation(String code) => throw _erreur;
  @override
  Future<void> retirerMembre(String uid) => throw _erreur;
  @override
  Future<void> quitter() async {}
}

// ---------------------------------------------------------------- Codes d'invitation

/// Sans 0/O, 1/I/L : pas de confusion en lisant le code à voix haute.
const alphabetCode = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
const longueurCode = 6;

String genererCode([Random? hasard]) {
  final r = hasard ?? Random.secure();
  return List.generate(longueurCode, (_) => alphabetCode[r.nextInt(alphabetCode.length)]).join();
}

/// Majuscules, sans espaces ni tirets (« abc 234 » → « ABC234 »).
String normaliserCode(String saisie) =>
    saisie.toUpperCase().replaceAll(RegExp(r'[\s\-]'), '');

/// Null si le code a la bonne forme, sinon le message à afficher.
String? verifierFormeCode(String? saisie) {
  final code = normaliserCode(saisie ?? '');
  if (code.isEmpty) return 'Tapez le code reçu du patron';
  if (code.length != longueurCode) return 'Le code a $longueurCode caractères';
  if (code.split('').any((c) => !alphabetCode.contains(c))) {
    return 'Ce code contient un caractère qui n\'existe pas dans les codes';
  }
  return null;
}

/// Présentation lisible : « ABC 234 ».
String afficherCode(String code) =>
    code.length == longueurCode ? '${code.substring(0, 3)} ${code.substring(3)}' : code;

// ---------------------------------------------------------------- Messages d'erreur

/// Traduit un code d'erreur Firebase (auth ou base) en phrase pour l'utilisateur.
String messageErreurFirebase(String code) => switch (code) {
      'network-request-failed' || 'unavailable' || 'deadline-exceeded' =>
        'Pas de connexion Internet. Vérifiez la connexion puis réessayez.',
      'email-already-in-use' =>
        'Cet e-mail a déjà un compte. Utilisez « Me connecter » à la place.',
      'invalid-email' => 'Cet e-mail n\'est pas valide.',
      'weak-password' => 'Mot de passe trop court : au moins 6 caractères.',
      'invalid-credential' || 'wrong-password' || 'user-not-found' || 'INVALID_LOGIN_CREDENTIALS' =>
        'E-mail ou mot de passe incorrect.',
      'user-disabled' => 'Ce compte a été désactivé.',
      'too-many-requests' => 'Trop d\'essais. Attendez quelques minutes puis réessayez.',
      'permission-denied' => 'Opération refusée par le serveur.',
      'operation-not-allowed' =>
        'Ce mode de connexion n\'est pas activé dans la console Firebase.',
      _ => 'Erreur du service en ligne ($code).',
    };

/// Vérification du formulaire du patron.
String? verifierEmail(String? v) {
  final t = (v ?? '').trim();
  if (t.isEmpty) return 'E-mail obligatoire';
  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)) return 'E-mail non valide';
  return null;
}

String? verifierMotDePasse(String? v) {
  if ((v ?? '').length < 6) return 'Au moins 6 caractères';
  return null;
}
