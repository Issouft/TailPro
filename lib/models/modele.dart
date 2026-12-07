import 'dart:convert';

const categoriesModele = ['Femme', 'Homme', 'Enfant', 'Mixte'];

/// Un modèle du catalogue de l'atelier (robe, boubou, chemise…).
class Modele {
  const Modele({
    this.id,
    required this.nom,
    required this.categorie,
    this.prixIndicatif,
    this.delaiJours,
    this.photos = const [],
    this.actif = true,
    required this.creeLe,
  });

  final int? id;
  final String nom;
  final String categorie;

  /// Prix de départ proposé dans la commande (FCFA).
  final int? prixIndicatif;

  /// Délai standard de confection, en jours ouvrés (null : délai par défaut).
  final int? delaiJours;

  /// Chemins des photos, dans le dossier de l'application.
  final List<String> photos;

  /// Un modèle déjà commandé est archivé plutôt que supprimé.
  final bool actif;
  final DateTime creeLe;

  String? get photoPrincipale => photos.isEmpty ? null : photos.first;

  factory Modele.fromMap(Map<String, Object?> m) => Modele(
        id: m['id'] as int,
        nom: m['nom'] as String,
        categorie: m['categorie'] as String,
        prixIndicatif: m['prix_indicatif'] as int?,
        delaiJours: m['delai_jours'] as int?,
        photos: (jsonDecode(m['photos'] as String) as List).cast<String>(),
        actif: (m['actif'] as int) == 1,
        creeLe: DateTime.parse(m['cree_le'] as String),
      );

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'nom': nom,
        'categorie': categorie,
        'prix_indicatif': prixIndicatif,
        'delai_jours': delaiJours,
        'photos': jsonEncode(photos),
        'actif': actif ? 1 : 0,
        'cree_le': creeLe.toIso8601String(),
      };
}
