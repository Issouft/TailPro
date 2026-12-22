/// Façon dont le client a payé.
enum MoyenPaiement {
  especes('Espèces'),
  mobileMoney('Mobile money'),
  autre('Autre'),

  /// Total versé avant l'existence de l'historique (base v9), sans détail connu.
  reprise('Déjà versé');

  const MoyenPaiement(this.libelle);
  final String libelle;

  /// Moyens proposés à la saisie.
  static const choix = [especes, mobileMoney, autre];

  /// Valeur stockée en base.
  String get code => switch (this) {
        especes => 'especes',
        mobileMoney => 'mobile_money',
        autre => 'autre',
        reprise => 'reprise',
      };

  static MoyenPaiement depuisCode(String code) =>
      values.firstWhere((m) => m.code == code, orElse: () => autre);
}

/// Un versement du client pour une commande.
class Paiement {
  const Paiement({
    this.id,
    required this.commandeId,
    required this.montant,
    required this.date,
    this.moyen = MoyenPaiement.especes,
    this.encaissePar = '',
  });

  final int? id;
  final int commandeId;
  final int montant;
  final DateTime date;
  final MoyenPaiement moyen;

  /// Nom de la personne connectée au moment de l'encaissement.
  final String encaissePar;

  factory Paiement.fromMap(Map<String, Object?> m) => Paiement(
        id: m['id'] as int,
        commandeId: m['commande_id'] as int,
        montant: m['montant'] as int,
        date: DateTime.parse(m['date'] as String),
        moyen: MoyenPaiement.depuisCode(m['moyen'] as String),
        encaissePar: m['encaisse_par'] as String,
      );

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'commande_id': commandeId,
        'montant': montant,
        'date': date.toIso8601String(),
        'moyen': moyen.code,
        'encaisse_par': encaissePar,
      };
}
