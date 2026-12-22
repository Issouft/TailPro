import 'dart:async';

/// Compte utilisateur authentifié (Firebase Auth ou fournisseur compatible).
class CompteCloud {
  const CompteCloud({
    required this.uid,
    required this.email,
    required this.nom,
    this.photoUrl,
  });

  final String uid;
  final String email;
  final String nom;
  final String? photoUrl;

  String get nomAffiche => nom.trim().isNotEmpty ? nom.trim() : email.split('@').first;
}

/// Exception métier traduite en français pour l'écran de connexion.
class AuthException implements Exception {
  const AuthException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Contrat d'authentification cloud (implémenté par Firebase Auth en production
/// et surchargé par un faux service dans les tests).
abstract class AuthService {
  /// Flux de l'état de connexion (émet l'utilisateur connecté ou null).
  Stream<CompteCloud?> get etatConnexion;

  /// Utilisateur actuellement connecté, ou null.
  CompteCloud? get utilisateurActuel;

  Future<CompteCloud> connecterEmail({
    required String email,
    required String motDePasse,
  });

  Future<CompteCloud> inscrireEmail({
    required String nom,
    required String email,
    required String motDePasse,
  });

  Future<CompteCloud> connecterGoogle();

  Future<void> reinitialiserMotDePasse(String email);

  Future<void> deconnecter();
}

/// Implémentation locale / mémoire (utilisée en mode hors-ligne sans Firebase
/// configuré, ainsi que dans les tests unitaires et widgets).
class AuthServiceMemoire implements AuthService {
  AuthServiceMemoire({CompteCloud? initial}) : _courant = initial;

  final _controleur = StreamController<CompteCloud?>.broadcast();
  final Map<String, ({String motDePasse, CompteCloud compte})> _comptes = {};
  CompteCloud? _courant;
  int _seq = 1;

  @override
  Stream<CompteCloud?> get etatConnexion async* {
    yield _courant;
    yield* _controleur.stream;
  }

  @override
  CompteCloud? get utilisateurActuel => _courant;

  void _emettre(CompteCloud? c) {
    _courant = c;
    if (!_controleur.isClosed) _controleur.add(c);
  }

  @override
  Future<CompteCloud> connecterEmail({
    required String email,
    required String motDePasse,
  }) async {
    final cle = email.trim().toLowerCase();
    final entree = _comptes[cle];
    if (entree == null || entree.motDePasse != motDePasse) {
      throw const AuthException('Email ou mot de passe incorrect.');
    }
    _emettre(entree.compte);
    return entree.compte;
  }

  @override
  Future<CompteCloud> inscrireEmail({
    required String nom,
    required String email,
    required String motDePasse,
  }) async {
    final cle = email.trim().toLowerCase();
    if (_comptes.containsKey(cle)) {
      throw const AuthException('Un compte existe déjà avec cette adresse email.');
    }
    if (motDePasse.length < 6) {
      throw const AuthException('Le mot de passe doit contenir au moins 6 caractères.');
    }
    final compte = CompteCloud(
      uid: 'user-${_seq++}',
      email: cle,
      nom: nom.trim(),
    );
    _comptes[cle] = (motDePasse: motDePasse, compte: compte);
    _emettre(compte);
    return compte;
  }

  @override
  Future<CompteCloud> connecterGoogle() async {
    final compte = _comptes['google@tailpro.local']?.compte ??
        CompteCloud(
          uid: 'google-${_seq++}',
          email: 'google@tailpro.local',
          nom: 'Compte Google',
        );
    _comptes['google@tailpro.local'] = (motDePasse: '', compte: compte);
    _emettre(compte);
    return compte;
  }

  @override
  Future<void> reinitialiserMotDePasse(String email) async {
    if (!email.contains('@')) {
      throw const AuthException('Adresse email invalide.');
    }
  }

  @override
  Future<void> deconnecter() async {
    _emettre(null);
  }

  void dispose() => _controleur.close();
}
