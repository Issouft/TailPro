import '../services/code_pin.dart';

/// Personne qui utilise l'appli sur ce téléphone (§ rôles : administrateur ou employé).
class Utilisateur {
  const Utilisateur({
    this.id,
    required this.nom,
    this.role = roleEmploye,
    this.pin,
    this.secours,
  });

  static const roleAdmin = 'admin';
  static const roleEmploye = 'employe';

  final int? id;
  final String nom;
  final String role;

  /// Empreinte du code PIN (null : pas de code).
  final String? pin;

  /// Empreinte du code de secours d'un administrateur (null : aucun).
  final String? secours;

  bool get estAdmin => role == roleAdmin;
  bool get aUnPin => pin != null;
  String get libelleRole => estAdmin ? 'Administrateur' : 'Employé';

  bool pinCorrect(String saisie) => CodePin.verifier(pin, saisie);

  bool secoursCorrect(String saisie) =>
      CodePin.verifier(secours, CodePin.normaliserSecours(saisie));

  factory Utilisateur.fromMap(Map<String, Object?> m) => Utilisateur(
        id: m['id'] as int,
        nom: m['nom'] as String,
        role: m['role'] as String,
        pin: m['pin'] as String?,
        secours: m['secours'] as String?,
      );
}

/// Le verrouillage est actif dès qu'un administrateur a choisi son code PIN.
/// Avant cela, l'appli s'ouvre directement, comme avant (aucun risque d'être bloqué).
bool verrouActif(List<Utilisateur> utilisateurs) =>
    utilisateurs.any((u) => u.estAdmin && u.aUnPin);

/// Raison pour laquelle [cible] ne peut pas perdre son rôle d'administrateur
/// (suppression ou passage employé), ou null si c'est possible.
String? motifGarderAdmin(List<Utilisateur> utilisateurs, Utilisateur cible, {int? moi}) {
  if (cible.id == moi) return 'Vous ne pouvez pas faire cela sur votre propre compte.';
  if (!cible.estAdmin) return null;
  final autres = utilisateurs.where((u) => u.estAdmin && u.aUnPin && u.id != cible.id);
  if (verrouActif(utilisateurs) && autres.isEmpty) {
    return 'Il faut garder au moins un administrateur avec un code PIN.';
  }
  return null;
}
