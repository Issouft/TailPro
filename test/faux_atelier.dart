import 'package:tail_pro/services/atelier_en_ligne.dart';

/// Remplace Firebase dans les tests : un seul atelier, gardé en mémoire.
/// Imite les règles du serveur (code à usage unique, expiration, rôles).
class FauxAtelier implements ServiceAtelier {
  EtatAtelier? etat;
  final membresParUid = <String, MembreAtelier>{};
  final codes = <String, InvitationAtelier>{};

  /// Mot de passe du patron (pour « Me connecter »).
  String? emailPatron;
  String? motDePassePatron;
  int _suivant = 0;

  @override
  bool get disponible => true;

  @override
  bool get telephoneEmploye => etat != null && !etat!.estAdmin;

  @override
  Future<EtatAtelier?> etatActuel() async => etat;

  @override
  Future<EtatAtelier> creerAtelier({
    required String nomAtelier,
    required String nom,
    required String email,
    required String motDePasse,
  }) async {
    if (email.trim() == emailPatron) {
      throw ErreurAtelier(messageErreurFirebase('email-already-in-use'));
    }
    emailPatron = email.trim();
    motDePassePatron = motDePasse;
    membresParUid['patron'] = MembreAtelier(uid: 'patron', nom: nom, role: roleAdminAtelier);
    return etat = EtatAtelier(
      atelierId: 'atelier-1',
      nomAtelier: nomAtelier,
      role: roleAdminAtelier,
      nom: nom,
      email: email.trim(),
    );
  }

  @override
  Future<EtatAtelier> connecterPatron({required String email, required String motDePasse}) async {
    if (email.trim() != emailPatron || motDePasse != motDePassePatron) {
      throw ErreurAtelier(messageErreurFirebase('invalid-credential'));
    }
    final patron = membresParUid['patron']!;
    return etat = EtatAtelier(
      atelierId: 'atelier-1',
      nomAtelier: 'Atelier',
      role: roleAdminAtelier,
      nom: patron.nom,
      email: emailPatron,
    );
  }

  int resetsEnvoyes = 0;

  @override
  Future<void> motDePasseOublie(String email) async => resetsEnvoyes++;

  @override
  Future<EtatAtelier> rejoindre({required String code, required String nom}) async {
    final inv = codes.remove(normaliserCode(code));
    if (inv == null) throw const ErreurAtelier('Code inconnu ou déjà utilisé.');
    if (inv.expiree(DateTime.now())) throw const ErreurAtelier('Ce code a expiré.');
    final uid = 'employe-${_suivant++}';
    membresParUid[uid] = MembreAtelier(uid: uid, nom: nom, role: roleEmployeAtelier);
    return etat = EtatAtelier(
      atelierId: 'atelier-1',
      nomAtelier: 'Atelier Awa',
      role: roleEmployeAtelier,
      nom: nom,
    );
  }

  @override
  Future<List<MembreAtelier>> membres(String atelierId) async => membresParUid.values.toList();

  @override
  Future<List<InvitationAtelier>> invitations(String atelierId) async => codes.values.toList();

  @override
  Future<InvitationAtelier> inviter(EtatAtelier atelier) async {
    final code = genererCode();
    return codes[code] =
        InvitationAtelier(code: code, expire: DateTime.now().add(dureeInvitation));
  }

  @override
  Future<void> annulerInvitation(String code) async => codes.remove(code);

  @override
  Future<void> retirerMembre(String uid) async => membresParUid.remove(uid);

  @override
  Future<void> quitter() async => etat = null;
}
