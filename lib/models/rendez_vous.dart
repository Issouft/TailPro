/// Types de rendez-vous saisis dans l'agenda (les livraisons viennent des commandes).
const typesRdv = {
  'essayage': 'Essayage',
  'mesure': 'Prise de mesures',
  'autre': 'Autre',
};

class RendezVous {
  const RendezVous({
    this.id,
    this.commandeId,
    required this.clientId,
    required this.type,
    required this.dateHeure,
    this.statut = 'prevu',
    this.note = '',
    this.clientNom = '',
    this.clientTelephone = '',
  });

  final int? id;
  final int? commandeId;
  final int clientId;
  final String type;
  final DateTime dateHeure;

  /// 'prevu', 'fait' ou 'annule'.
  final String statut;
  final String note;

  final String clientNom;
  final String clientTelephone;

  String get libelleType => typesRdv[type] ?? type;

  factory RendezVous.fromMap(Map<String, Object?> m) => RendezVous(
        id: m['id'] as int,
        commandeId: m['commande_id'] as int?,
        clientId: m['client_id'] as int,
        type: m['type'] as String,
        dateHeure: DateTime.parse(m['date_heure'] as String),
        statut: m['statut'] as String,
        note: m['note'] as String,
        clientNom: (m['client_nom'] as String?)?.trim() ?? '',
        clientTelephone: (m['client_tel'] as String?) ?? '',
      );

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'commande_id': commandeId,
        'client_id': clientId,
        'type': type,
        'date_heure': dateHeure.toIso8601String(),
        'statut': statut,
        'note': note,
      };
}
