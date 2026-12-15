const gabarits = ['homme', 'femme', 'enfant'];

const libellesGabarit = {'homme': 'Homme', 'femme': 'Femme', 'enfant': 'Enfant'};

/// Types d'éléments / vêtements pour lesquels on prend des mesures.
const typesVetement = [
  'ensemble',
  'chemise',
  'pantalon',
  'robe',
  'jupe',
  'boubou',
  'autre',
];

const libellesTypeVetement = {
  'ensemble': 'Ensemble / Complet',
  'chemise': 'Chemise / Haut',
  'pantalon': 'Pantalon',
  'robe': 'Robe',
  'jupe': 'Jupe / Pagne',
  'boubou': 'Boubou',
  'autre': 'Autre',
};

/// Champs standards associés à chaque type d'élément.
const _champsParVetement = <String, Set<String>>{
  'chemise': {
    'Tour de cou',
    'Épaules',
    'Poitrine',
    'Taille',
    'Longueur buste',
    'Longueur manche',
    'Tour de bras',
    'Poignet',
  },
  'pantalon': {
    'Taille',
    'Bassin',
    'Tour de cuisse',
    'Longueur pantalon',
    'Bas de pantalon',
  },
  'robe': {
    'Tour de cou',
    'Épaules',
    'Poitrine',
    'Taille',
    'Bassin',
    'Longueur buste',
    'Longueur manche',
    'Tour de bras',
    'Longueur totale',
  },
  'jupe': {
    'Taille',
    'Bassin',
    'Longueur jupe/pagne',
  },
  'boubou': {
    'Tour de cou',
    'Épaules',
    'Poitrine',
    'Longueur manche',
    'Tour de bras',
    'Longueur totale',
  },
};

const _tousChampsStandards = {
  'Tour de cou',
  'Épaules',
  'Poitrine',
  'Taille',
  'Bassin',
  'Longueur buste',
  'Longueur manche',
  'Tour de bras',
  'Poignet',
  'Longueur totale',
  'Tour de cuisse',
  'Longueur pantalon',
  'Bas de pantalon',
  'Longueur jupe/pagne',
};

/// Filtre les champs d'un gabarit selon le type d'élément choisi.
/// Les champs personnalisés ajoutés par l'atelier restent toujours affichés.
List<ChampMesure> filtrerChampsParVetement(List<ChampMesure> champs, String typeVetement) {
  final cibles = _champsParVetement[typeVetement];
  if (cibles == null) return champs;
  return [
    for (final c in champs)
      if (cibles.contains(c.libelle) || !_tousChampsStandards.contains(c.libelle)) c,
  ];
}

/// Un champ du gabarit de mesures (paramétrable par l'atelier).
class ChampMesure {
  const ChampMesure({
    this.id,
    required this.libelle,
    required this.gabarit,
    required this.ordre,
    this.unite = 'cm',
    this.actif = true,
    this.minVal,
    this.maxVal,
  });

  final int? id;
  final String libelle;
  final String gabarit;
  final int ordre;
  final String unite;
  final bool actif;
  final double? minVal;
  final double? maxVal;

  /// Vrai si la valeur sort de la plage habituelle (alerte, pas blocage).
  bool horsPlage(double v) =>
      (minVal != null && v < minVal!) || (maxVal != null && v > maxVal!);

  factory ChampMesure.fromMap(Map<String, Object?> m) => ChampMesure(
        id: m['id'] as int,
        libelle: m['libelle'] as String,
        gabarit: m['gabarit'] as String,
        ordre: m['ordre'] as int,
        unite: m['unite'] as String,
        actif: (m['actif'] as int) == 1,
        minVal: (m['min_val'] as num?)?.toDouble(),
        maxVal: (m['max_val'] as num?)?.toDouble(),
      );
}

/// Une prise de mesures datée ; les anciennes restent consultables (F-M5).
class PriseMesure {
  const PriseMesure({
    this.id,
    required this.clientId,
    required this.gabarit,
    this.typeVetement = 'ensemble',
    required this.date,
    this.remarque = '',
    this.valeurs = const [],
  });

  final int? id;
  final int clientId;
  final String gabarit;
  final String typeVetement;
  final DateTime date;
  final String remarque;
  final List<ValeurMesure> valeurs;

  String get libelleTypeVetement => libellesTypeVetement[typeVetement] ?? typeVetement;

  factory PriseMesure.fromMap(Map<String, Object?> m,
          [List<ValeurMesure> valeurs = const []]) =>
      PriseMesure(
        id: m['id'] as int,
        clientId: m['client_id'] as int,
        gabarit: m['gabarit'] as String,
        typeVetement: (m['type_vetement'] as String?) ?? 'ensemble',
        date: DateTime.parse(m['date'] as String),
        remarque: m['remarque'] as String,
        valeurs: valeurs,
      );
}

class ValeurMesure {
  const ValeurMesure({
    this.id,
    required this.champId,
    required this.valeur,
    this.remarque = '',
    this.libelle = '',
    this.unite = 'cm',
  });

  final int? id;
  final int champId;
  final double valeur;
  final String remarque;

  /// Libellé et unité du champ, joints à la lecture.
  final String libelle;
  final String unite;

  factory ValeurMesure.fromMap(Map<String, Object?> m) => ValeurMesure(
        id: m['id'] as int,
        champId: m['champ_id'] as int,
        valeur: (m['valeur'] as num).toDouble(),
        remarque: m['remarque'] as String,
        libelle: (m['libelle'] as String?) ?? '',
        unite: (m['unite'] as String?) ?? 'cm',
      );
}

String formatValeur(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
