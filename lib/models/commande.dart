import 'dart:convert';

import '../core/format.dart';

/// Étapes d'une commande, dans l'ordre. Une commande validée part directement
/// en couture (l'ancienne étape « Enregistrée » a été fusionnée avec elle, base v5).
enum StatutCommande {
  enCours('En couture'),
  prete('Prête'),
  livree('Livrée'),
  annulee('Annulée');

  const StatutCommande(this.libelle);
  final String libelle;

  /// Valeur stockée en base.
  String get code => switch (this) {
        enCours => 'en_cours',
        prete => 'prete',
        livree => 'livree',
        annulee => 'annulee',
      };

  /// Un code inconnu (dont l'ancien 'enregistree') est lu comme « En couture ».
  static StatutCommande depuisCode(String code) =>
      values.firstWhere((s) => s.code == code, orElse: () => enCours);

  /// Étape suivante (null si la commande est terminée).
  StatutCommande? get suivant => switch (this) {
        enCours => prete,
        prete => livree,
        _ => null,
      };

  bool get termine => this == livree || this == annulee;
}

/// Un tissu de la commande (une commande peut en avoir plusieurs : pagne, doublure…).
class Tissu {
  const Tissu({this.source = 'client', this.photo, this.description = ''});

  /// 'client' (tissu apporté) ou 'atelier' (fourni par l'atelier).
  final String source;
  final String? photo;

  /// Précision libre : « doublure », « wax bleu, 3 m »…
  final String description;

  bool get fourniParAtelier => source == 'atelier';
  String get libelleSource => fourniParAtelier ? 'Fourni par l\'atelier' : 'Apporté par le client';

  Tissu copie({String? source, String? photo, bool sansPhoto = false, String? description}) => Tissu(
        source: source ?? this.source,
        photo: sansPhoto ? null : (photo ?? this.photo),
        description: description ?? this.description,
      );

  factory Tissu.fromJson(Map<String, Object?> j) => Tissu(
        source: (j['source'] as String?) ?? 'client',
        photo: j['photo'] as String?,
        description: (j['description'] as String?) ?? '',
      );

  Map<String, Object?> toJson() => {
        'source': source,
        if (photo != null) 'photo': photo,
        if (description.isNotEmpty) 'description': description,
      };

  static List<Tissu> listeDepuisJson(String? json) => [
        for (final t in (jsonDecode(json ?? '[]') as List).cast<Map<String, Object?>>())
          Tissu.fromJson(t),
      ];

  static String listeVersJson(List<Tissu> tissus) =>
      jsonEncode([for (final t in tissus) t.toJson()]);
}

class Commande {
  const Commande({
    this.id,
    required this.clientId,
    this.priseId,
    required this.dateCommande,
    this.tissus = const [],
    this.quantite = 1,
    this.prixTotal = 0,
    this.avance = 0,
    this.statut = StatutCommande.enCours,
    required this.dateRdv,
    this.dateRdvManuelle = false,
    this.note = '',
    this.modeleIds = const [],
    this.photosModele = const [],
    this.clientNom = '',
    this.clientTelephone = '',
    this.modelesNoms = '',
  });

  final int? id;
  final int clientId;

  /// Prise de mesures utilisée pour la confection (et point de départ du délai).
  final int? priseId;
  final DateTime dateCommande;

  /// Tissus de la commande, dans l'ordre de saisie (liste vide : non précisé).
  final List<Tissu> tissus;
  final int quantite;
  final int prixTotal;

  /// Somme déjà versée : total des paiements (table `paiements`). À la création,
  /// c'est l'avance, enregistrée comme premier paiement ; ignorée ensuite.
  final int avance;
  final StatutCommande statut;

  /// Date de livraison prévue (jour).
  final DateTime dateRdv;

  /// Vrai si le couturier a fixé la date lui-même.
  final bool dateRdvManuelle;
  final String note;
  final List<int> modeleIds;

  /// Photos du modèle voulu par le client (photo prise ou importée),
  /// en plus ou à la place des modèles du catalogue.
  final List<String> photosModele;

  /// Champs joints à la lecture.
  final String clientNom;
  final String clientTelephone;
  final String modelesNoms;

  /// Toutes les photos rattachées à la commande (modèle et tissus).
  List<String> get toutesLesPhotos =>
      [...photosModele, for (final t in tissus) ?t.photo];

  int get reste => prixTotal - avance;
  bool get solde => reste <= 0;

  bool enRetard(DateTime aujourdhui) => !statut.termine && dateRdv.isBefore(jour(aujourdhui));

  factory Commande.fromMap(Map<String, Object?> m, [List<int> modeleIds = const []]) => Commande(
        id: m['id'] as int,
        clientId: m['client_id'] as int,
        priseId: m['prise_id'] as int?,
        dateCommande: DateTime.parse(m['date_commande'] as String),
        tissus: Tissu.listeDepuisJson(m['tissus'] as String?),
        quantite: m['quantite'] as int,
        prixTotal: m['prix_total'] as int,
        avance: (m['total_verse'] as int?) ?? 0,
        statut: StatutCommande.depuisCode(m['statut'] as String),
        dateRdv: DateTime.parse(m['date_rdv'] as String),
        dateRdvManuelle: (m['date_rdv_manuelle'] as int) == 1,
        note: m['note'] as String,
        modeleIds: modeleIds,
        photosModele: (jsonDecode((m['photos_modele'] as String?) ?? '[]') as List).cast<String>(),
        clientNom: (m['client_nom'] as String?)?.trim() ?? '',
        clientTelephone: (m['client_tel'] as String?) ?? '',
        modelesNoms: (m['modeles_noms'] as String?) ?? '',
      );

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'client_id': clientId,
        'prise_id': priseId,
        'date_commande': dateCommande.toIso8601String(),
        'tissus': Tissu.listeVersJson(tissus),
        'quantite': quantite,
        'prix_total': prixTotal,
        'statut': statut.code,
        'date_rdv': isoJour(dateRdv),
        'date_rdv_manuelle': dateRdvManuelle ? 1 : 0,
        'note': note,
        'photos_modele': jsonEncode(photosModele),
      };
}
