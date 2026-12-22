import '../core/format.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/background_pattern.dart';

class PeriodeForteDemande {
  const PeriodeForteDemande({
    this.id,
    required this.libelle,
    required this.debut,
    required this.fin,
    required this.joursSupp,
  });

  final int? id;
  final String libelle;
  final DateTime debut;
  final DateTime fin;
  final int joursSupp;

  bool contient(DateTime d) {
    final j = jour(d);
    return !j.isBefore(jour(debut)) && !j.isAfter(jour(fin));
  }

  factory PeriodeForteDemande.fromMap(Map<String, Object?> m) => PeriodeForteDemande(
        id: m['id'] as int,
        libelle: m['libelle'] as String,
        debut: DateTime.parse(m['debut'] as String),
        fin: DateTime.parse(m['fin'] as String),
        joursSupp: m['jours_supp'] as int,
      );
}

class Parametres {
  const Parametres({
    this.nomAtelier = 'Mon atelier',
    this.logo,
    this.telephone = '',
    this.joursTravailles = const {1, 2, 3, 4, 5, 6},
    this.joursFeries = const {},
    this.capaciteJour = 5,
    this.delaiDefaut = 7,
    this.joursParPieceSupp = 1,
    this.unite = 'cm',
    this.notifActives = true,
    this.notifHeure = 7 * 60 + 30,
    this.notifRdvMinutes = 60,
    this.verrouMinutes = 5,
    this.biometrieActive = true,
    this.themeId = 'daylight_light',
    this.motifId = 'faso_diamonds',
  });

  final String nomAtelier;
  final String? logo;
  final String telephone;

  /// Jours travaillés : DateTime.monday (1) … DateTime.sunday (7).
  final Set<int> joursTravailles;
  final Set<DateTime> joursFeries;

  /// Nombre de livraisons possibles par jour.
  final int capaciteJour;
  final int delaiDefaut;
  final int joursParPieceSupp;
  final String unite;

  /// Rappels sur le téléphone (récapitulatif du matin, rendez-vous).
  final bool notifActives;

  /// Heure du récapitulatif du matin, en minutes depuis minuit (450 = 7 h 30).
  final int notifHeure;

  /// Minutes avant un rendez-vous pour le rappeler (0 : pas de rappel).
  final int notifRdvMinutes;

  /// Minutes hors de l'appli avant de redemander le code PIN. Réglé dans l'écran
  /// des utilisateurs (ParametresRepository.enregistrerVerrou), hors de [toMap].
  final int verrouMinutes;

  /// Déverrouillage biométrique (empreinte / visage), réglé dans l'écran
  /// des utilisateurs (`ParametresRepository.enregistrerBiometrie`), hors de [toMap].
  final bool biometrieActive;

  /// Thème et motif d'arrière-plan, enregistrés en direct via
  /// `ParametresRepository.enregistrerApparence`, hors de [toMap].
  final String themeId;
  final String motifId;

  AppThemePreset get themePreset => AppThemePreset.fromId(themeId);
  AppBackgroundPattern get motif => AppBackgroundPattern.fromId(motifId);

  factory Parametres.fromMap(Map<String, Object?> m) => Parametres(
        nomAtelier: m['nom_atelier'] as String,
        logo: m['logo'] as String?,
        telephone: m['telephone'] as String,
        joursTravailles: (m['jours_travailles'] as String)
            .split(',')
            .where((s) => s.isNotEmpty)
            .map(int.parse)
            .toSet(),
        joursFeries: (m['jours_feries'] as String)
            .split(',')
            .where((s) => s.isNotEmpty)
            .map((s) => jour(DateTime.parse(s)))
            .toSet(),
        capaciteJour: m['capacite_jour'] as int,
        delaiDefaut: m['delai_defaut'] as int,
        joursParPieceSupp: m['jours_par_piece_supp'] as int,
        unite: m['unite'] as String,
        notifActives: ((m['notif_actives'] as int?) ?? 1) == 1,
        notifHeure: (m['notif_heure'] as int?) ?? 7 * 60 + 30,
        notifRdvMinutes: (m['notif_rdv_minutes'] as int?) ?? 60,
        verrouMinutes: (m['verrou_minutes'] as int?) ?? 5,
        biometrieActive: ((m['biometrie_active'] as int?) ?? 1) == 1,
        themeId: (m['theme_id'] as String?) ?? 'daylight_light',
        motifId: (m['motif_id'] as String?) ?? 'faso_diamonds',
      );

  Parametres copyWith({
    bool? notifActives,
    int? notifHeure,
    int? notifRdvMinutes,
    String? nomAtelier,
    String? logo,
    bool sansLogo = false,
    String? telephone,
    Set<int>? joursTravailles,
    Set<DateTime>? joursFeries,
    int? capaciteJour,
    int? delaiDefaut,
    int? joursParPieceSupp,
    String? themeId,
    String? motifId,
  }) =>
      Parametres(
        nomAtelier: nomAtelier ?? this.nomAtelier,
        logo: sansLogo ? null : (logo ?? this.logo),
        telephone: telephone ?? this.telephone,
        joursTravailles: joursTravailles ?? this.joursTravailles,
        joursFeries: joursFeries ?? this.joursFeries,
        capaciteJour: capaciteJour ?? this.capaciteJour,
        delaiDefaut: delaiDefaut ?? this.delaiDefaut,
        joursParPieceSupp: joursParPieceSupp ?? this.joursParPieceSupp,
        unite: unite,
        notifActives: notifActives ?? this.notifActives,
        notifHeure: notifHeure ?? this.notifHeure,
        notifRdvMinutes: notifRdvMinutes ?? this.notifRdvMinutes,
        verrouMinutes: verrouMinutes,
        biometrieActive: biometrieActive,
        themeId: themeId ?? this.themeId,
        motifId: motifId ?? this.motifId,
      );

  Map<String, Object?> toMap() => {
        'nom_atelier': nomAtelier,
        'logo': logo,
        'telephone': telephone,
        'jours_travailles': (joursTravailles.toList()..sort()).join(','),
        'jours_feries': (joursFeries.toList()..sort()).map(isoJour).join(','),
        'capacite_jour': capaciteJour,
        'delai_defaut': delaiDefaut,
        'jours_par_piece_supp': joursParPieceSupp,
        'unite': unite,
        'notif_actives': notifActives ? 1 : 0,
        'notif_heure': notifHeure,
        'notif_rdv_minutes': notifRdvMinutes,
      };
}
