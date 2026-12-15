import '../core/format.dart';
import '../models/commande.dart';

/// Périodes d'analyse disponibles dans le bilan financier.
enum PeriodeFinances {
  semaine('7 jours'),
  mois('Ce mois'),
  annee('Cette année'),
  tout('Tout');

  const PeriodeFinances(this.libelle);
  final String libelle;
}

/// Agrégat mensuel pour l'évolution du chiffre d'affaires.
class MoisChiffre {
  const MoisChiffre({
    required this.mois,
    required this.total,
    required this.encaisse,
    required this.nbCommandes,
  });

  final DateTime mois;
  final int total;
  final int encaisse;
  final int nbCommandes;
}

/// Synthèse financière et opérationnelle de l'atelier (réservée à l'administrateur).
class BilanFinancier {
  const BilanFinancier({
    required this.chiffreAffaires,
    required this.encaisse,
    required this.resteAEncaisser,
    required this.nbCommandes,
    required this.nbLivrees,
    required this.nbEnRetard,
    required this.impayes,
    required this.topModeles,
    required this.evolutionMensuelle,
    required this.commandesPeriode,
  });

  final int chiffreAffaires;
  final int encaisse;
  final int resteAEncaisser;
  final int nbCommandes;
  final int nbLivrees;
  final int nbEnRetard;

  /// Commandes non annulées ayant un reste à payer > 0, triées par reste décroissant.
  final List<Commande> impayes;

  /// Top 5 des modèles les plus commandés sur la période.
  final List<(String nom, int count)> topModeles;

  /// Évolution sur les 6 derniers mois (toujours calculée sur l'historique complet).
  final List<MoisChiffre> evolutionMensuelle;

  /// Commandes non annulées retenues sur la période (pour l'export CSV).
  final List<Commande> commandesPeriode;
}

/// Calcule le bilan financier à partir de toutes les commandes enregistrées.
/// Fonction pure : facilement testable sans base SQLite.
BilanFinancier calculerBilanFinancier(
  List<Commande> toutes, {
  required PeriodeFinances periode,
  DateTime? maintenant,
}) {
  final ref = maintenant ?? DateTime.now();
  final auj = jour(ref);
  final valides = toutes.where((c) => c.statut != StatutCommande.annulee).toList();

  bool dansPeriode(Commande c) {
    final d = jour(c.dateCommande);
    return switch (periode) {
      PeriodeFinances.semaine => !d.isBefore(auj.subtract(const Duration(days: 6))),
      PeriodeFinances.mois => d.year == auj.year && d.month == auj.month,
      PeriodeFinances.annee => d.year == auj.year,
      PeriodeFinances.tout => true,
    };
  }

  final filtrees = valides.where(dansPeriode).toList();

  var ca = 0;
  var encaisse = 0;
  var resteTotal = 0;
  var livrees = 0;
  var enRetard = 0;
  final impayes = <Commande>[];
  final compteursModeles = <String, int>{};

  for (final c in filtrees) {
    ca += c.prixTotal;
    encaisse += c.avance;
    if (c.reste > 0) {
      resteTotal += c.reste;
      impayes.add(c);
    }
    if (c.statut == StatutCommande.livree) livrees++;
    if (c.enRetard(ref)) enRetard++;

    if (c.modelesNoms.isNotEmpty) {
      for (final brut in c.modelesNoms.split(',')) {
        final nom = brut.trim();
        if (nom.isEmpty) continue;
        compteursModeles[nom] = (compteursModeles[nom] ?? 0) + c.quantite;
      }
    }
  }

  impayes.sort((a, b) {
    final diff = b.reste.compareTo(a.reste);
    return diff != 0 ? diff : a.dateRdv.compareTo(b.dateRdv);
  });

  final topModeles = compteursModeles.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));

  // 6 derniers mois (du plus ancien au plus récent) sur toutes les commandes valides.
  final evolution = <MoisChiffre>[];
  for (var i = 5; i >= 0; i--) {
    final m = DateTime(auj.year, auj.month - i, 1);
    var totalMois = 0;
    var encaisseMois = 0;
    var nbMois = 0;
    for (final c in valides) {
      if (c.dateCommande.year == m.year && c.dateCommande.month == m.month) {
        totalMois += c.prixTotal;
        encaisseMois += c.avance;
        nbMois++;
      }
    }
    evolution.add(MoisChiffre(
      mois: m,
      total: totalMois,
      encaisse: encaisseMois,
      nbCommandes: nbMois,
    ));
  }

  return BilanFinancier(
    chiffreAffaires: ca,
    encaisse: encaisse,
    resteAEncaisser: resteTotal,
    nbCommandes: filtrees.length,
    nbLivrees: livrees,
    nbEnRetard: enRetard,
    impayes: impayes,
    topModeles: [for (final e in topModeles.take(5)) (e.key, e.value)],
    evolutionMensuelle: evolution,
    commandesPeriode: filtrees,
  );
}

/// Exporte une liste de commandes en CSV (séparateur `;`, compatible Excel français).
String exporterCommandesCsv(List<Commande> commandes) {
  String champ(String v) {
    final propre = v.replaceAll('\r', ' ').replaceAll('\n', ' ');
    if (propre.contains(';') || propre.contains('"')) {
      return '"${propre.replaceAll('"', '""')}"';
    }
    return propre;
  }

  final lignes = <String>[
    'N°;Date commande;Client;Téléphone;Modèles;Quantité;Statut;Date livraison;Prix total (FCFA);Déjà versé (FCFA);Reste à payer (FCFA)',
    for (final c in commandes)
      [
        '${c.id ?? ''}',
        formatDateCourte(c.dateCommande),
        champ(c.clientNom),
        champ(c.clientTelephone),
        champ(c.modelesNoms.isNotEmpty ? c.modelesNoms : (c.photosModele.isNotEmpty ? 'Modèle en photo' : '')),
        '${c.quantite}',
        champ(c.statut.libelle),
        formatDateCourte(c.dateRdv),
        '${c.prixTotal}',
        '${c.avance}',
        '${c.reste < 0 ? 0 : c.reste}',
      ].join(';'),
  ];
  // BOM UTF-8 pour une ouverture sans accent cassé dans Excel.
  return '\uFEFF${lignes.join('\n')}';
}
