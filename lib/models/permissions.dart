import 'dart:convert';

/// Préréglages de rôles d'un atelier Tail Pro.
enum RolePreset {
  chefAtelier('chef_atelier', 'Chef d\'atelier', 'Accès complet à tout l\'atelier'),
  gerant('gerant', 'Gérant', 'Clients, commandes, finances, suppressions et catalogue'),
  receptionniste('receptionniste', 'Réceptionniste', 'Accueil, commandes, prix et encaissements'),
  tailleur('tailleur', 'Tailleur', 'Clients, mesures, commandes et agenda (sans prix ni suppression)'),
  personnalise('personnalise', 'Personnalisé', 'Permissions choisies sur mesure');

  const RolePreset(this.id, this.libelle, this.description);

  final String id;
  final String libelle;
  final String description;

  static RolePreset depuisId(String? id) => RolePreset.values.firstWhere(
        (r) => r.id == id,
        orElse: () => RolePreset.tailleur,
      );

  /// Permissions par défaut associées au préréglage.
  PermissionsAtelier get permissionsParDefaut => switch (this) {
        RolePreset.chefAtelier => PermissionsAtelier.toutes,
        RolePreset.gerant => const PermissionsAtelier(
            voirFinances: true,
            encaisser: true,
            supprimer: true,
            gererCatalogue: true,
            gererParametres: false,
            gererEquipe: false,
          ),
        RolePreset.receptionniste => const PermissionsAtelier(
            voirFinances: true,
            encaisser: true,
            supprimer: false,
            gererCatalogue: false,
            gererParametres: false,
            gererEquipe: false,
          ),
        RolePreset.tailleur => PermissionsAtelier.aucune,
        RolePreset.personnalise => PermissionsAtelier.aucune,
      };
}

/// Permissions granulaires d'un membre dans l'atelier.
class PermissionsAtelier {
  const PermissionsAtelier({
    this.voirFinances = false,
    this.encaisser = false,
    this.supprimer = false,
    this.gererCatalogue = false,
    this.gererParametres = false,
    this.gererEquipe = false,
  });

  /// Toutes les permissions (Chef d'atelier / Administrateur complet).
  static const toutes = PermissionsAtelier(
    voirFinances: true,
    encaisser: true,
    supprimer: true,
    gererCatalogue: true,
    gererParametres: true,
    gererEquipe: true,
  );

  /// Accès de base (clients, mesures, commandes, agenda, consultation catalogue).
  static const aucune = PermissionsAtelier();

  /// Voir les prix indicatifs, montants, avances, restes à payer et bilan financier.
  final bool voirFinances;

  /// Enregistrer une avance ou encaisser le paiement d'une commande.
  final bool encaisser;

  /// Supprimer un client, une commande, un modèle ou un rendez-vous.
  final bool supprimer;

  /// Ajouter, modifier ou archiver des modèles du catalogue.
  final bool gererCatalogue;

  /// Accéder aux paramètres de l'atelier, champs de mesure et sauvegardes.
  final bool gererParametres;

  /// Inviter des membres (QR code), modifier leurs permissions ou révoquer un accès.
  final bool gererEquipe;

  /// Vrai si le membre dispose de tous les droits d'administration.
  bool get estComplet =>
      voirFinances && encaisser && supprimer && gererCatalogue && gererParametres && gererEquipe;

  /// Retourne le préréglage correspondant exactement à ces permissions, ou [RolePreset.personnalise].
  RolePreset detecterRolePreset({bool estProprietaire = false}) {
    if (estProprietaire) return RolePreset.chefAtelier;
    for (final preset in [RolePreset.gerant, RolePreset.receptionniste, RolePreset.tailleur]) {
      if (preset.permissionsParDefaut == this) return preset;
    }
    if (estComplet) return RolePreset.chefAtelier;
    return RolePreset.personnalise;
  }

  /// Liste courte des permissions actives pour l'affichage (chips / sous-titres).
  List<String> get libellesActifs => [
        if (voirFinances) 'Prix & finances',
        if (encaisser) 'Encaissements',
        if (supprimer) 'Suppressions',
        if (gererCatalogue) 'Catalogue',
        if (gererParametres) 'Paramètres',
        if (gererEquipe) 'Équipe',
      ];

  PermissionsAtelier copyWith({
    bool? voirFinances,
    bool? encaisser,
    bool? supprimer,
    bool? gererCatalogue,
    bool? gererParametres,
    bool? gererEquipe,
  }) =>
      PermissionsAtelier(
        voirFinances: voirFinances ?? this.voirFinances,
        encaisser: encaisser ?? this.encaisser,
        supprimer: supprimer ?? this.supprimer,
        gererCatalogue: gererCatalogue ?? this.gererCatalogue,
        gererParametres: gererParametres ?? this.gererParametres,
        gererEquipe: gererEquipe ?? this.gererEquipe,
      );

  Map<String, Object?> toMap() => {
        'voirFinances': voirFinances,
        'encaisser': encaisser,
        'supprimer': supprimer,
        'gererCatalogue': gererCatalogue,
        'gererParametres': gererParametres,
        'gererEquipe': gererEquipe,
      };

  factory PermissionsAtelier.fromMap(Map<String, Object?>? m) {
    if (m == null) return PermissionsAtelier.aucune;
    return PermissionsAtelier(
      voirFinances: m['voirFinances'] == true,
      encaisser: m['encaisser'] == true,
      supprimer: m['supprimer'] == true,
      gererCatalogue: m['gererCatalogue'] == true,
      gererParametres: m['gererParametres'] == true,
      gererEquipe: m['gererEquipe'] == true,
    );
  }

  String toJson() => jsonEncode(toMap());

  factory PermissionsAtelier.fromJson(String? raw) {
    if (raw == null || raw.isEmpty) return PermissionsAtelier.aucune;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, Object?>) return PermissionsAtelier.fromMap(decoded);
      if (decoded is Map) {
        return PermissionsAtelier.fromMap(decoded.map((k, v) => MapEntry('$k', v)));
      }
    } catch (_) {}
    return PermissionsAtelier.aucune;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PermissionsAtelier &&
          voirFinances == other.voirFinances &&
          encaisser == other.encaisser &&
          supprimer == other.supprimer &&
          gererCatalogue == other.gererCatalogue &&
          gererParametres == other.gererParametres &&
          gererEquipe == other.gererEquipe;

  @override
  int get hashCode => Object.hash(
        voirFinances,
        encaisser,
        supprimer,
        gererCatalogue,
        gererParametres,
        gererEquipe,
      );
}
