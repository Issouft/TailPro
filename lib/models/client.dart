class Client {
  const Client({
    this.id,
    required this.nom,
    this.prenom = '',
    this.telephone = '',
    this.sexe = 'F',
    this.quartier = '',
    this.photo,
    this.note = '',
    this.archive = false,
    required this.creeLe,
  });

  final int? id;
  final String nom;
  final String prenom;
  final String telephone;

  /// 'H' ou 'F'.
  final String sexe;
  final String quartier;
  final String? photo;
  final String note;
  final bool archive;
  final DateTime creeLe;

  String get nomComplet => [prenom, nom].where((s) => s.isNotEmpty).join(' ');

  String get initiales {
    final p = prenom.isNotEmpty ? prenom[0] : '';
    final n = nom.isNotEmpty ? nom[0] : '';
    return (p + n).toUpperCase();
  }

  /// Gabarit de mesures proposé par défaut selon le sexe.
  String get gabaritParDefaut => sexe == 'H' ? 'homme' : 'femme';

  factory Client.fromMap(Map<String, Object?> m) => Client(
        id: m['id'] as int,
        nom: m['nom'] as String,
        prenom: m['prenom'] as String,
        telephone: m['telephone'] as String,
        sexe: m['sexe'] as String,
        quartier: m['quartier'] as String,
        photo: m['photo'] as String?,
        note: m['note'] as String,
        archive: (m['archive'] as int) == 1,
        creeLe: DateTime.parse(m['cree_le'] as String),
      );

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'nom': nom,
        'prenom': prenom,
        'telephone': telephone,
        'sexe': sexe,
        'quartier': quartier,
        'photo': photo,
        'note': note,
        'archive': archive ? 1 : 0,
        'cree_le': creeLe.toIso8601String(),
      };

  Client copyWith({bool? archive}) => Client(
        id: id,
        nom: nom,
        prenom: prenom,
        telephone: telephone,
        sexe: sexe,
        quartier: quartier,
        photo: photo,
        note: note,
        archive: archive ?? this.archive,
        creeLe: creeLe,
      );
}
