import '../core/format.dart';
import '../models/parametres.dart';

/// Résultat du calcul : la date proposée et le détail affiché au couturier.
class PropositionDate {
  const PropositionDate({
    required this.date,
    required this.delaiJoursOuvres,
    required this.details,
  });

  final DateTime date;
  final int delaiJoursOuvres;
  final List<String> details;
}

/// Calcul de la date de rendez-vous (cahier des charges, règle 4.1).
///
/// La date calculée n'est qu'une proposition : le couturier peut toujours
/// saisir sa propre date. [avertissementsDateManuelle] signale les dates
/// manuelles à risque sans jamais les bloquer.
class CalculDateLivraison {
  const CalculDateLivraison(this.parametres, {this.periodes = const []});

  final Parametres parametres;
  final List<PeriodeForteDemande> periodes;

  bool estJourOuvre(DateTime d) {
    // Garde-fou : si aucun jour n'est coché, on considère tous les jours ouvrés.
    final travailles = parametres.joursTravailles.isEmpty
        ? const {1, 2, 3, 4, 5, 6, 7}
        : parametres.joursTravailles;
    return travailles.contains(d.weekday) && !parametres.joursFeries.contains(jour(d));
  }

  DateTime prochainJourOuvre(DateTime d) {
    var j = jour(d);
    // Au plus un an de recherche, pour ne jamais boucler indéfiniment.
    for (var i = 0; i < 366 && !estJourOuvre(j); i++) {
      j = j.add(const Duration(days: 1));
    }
    return j;
  }

  DateTime ajouterJoursOuvres(DateTime depart, int n) {
    var j = jour(depart);
    var restants = n;
    var garde = 0;
    while (restants > 0 && garde++ < 3660) {
      j = DateTime(j.year, j.month, j.day + 1);
      if (estJourOuvre(j)) restants--;
    }
    return j;
  }

  /// [dateDepart] : date de la prise de mesures liée à la commande (date de
  /// commande si le client n'a pas encore de mesures). Le délai court à partir de là.
  /// [delaisModeles] : délai standard de chaque modèle de la commande (null = non renseigné).
  /// [livraisonsPrevues] : nombre de livraisons déjà prévues par jour.
  /// [auPlusTot] : en général aujourd'hui. Si les mesures sont si anciennes que
  /// la date tomberait avant, le délai est recompté à partir de [auPlusTot].
  PropositionDate proposer({
    required DateTime dateDepart,
    List<int?> delaisModeles = const [],
    int quantite = 1,
    Map<DateTime, int> livraisonsPrevues = const {},
    DateTime? auPlusTot,
  }) {
    final details = <String>[];

    // 1. Délai de base : le plus long des modèles, sinon le délai par défaut.
    final connus = delaisModeles.whereType<int>().toList();
    int delai;
    if (connus.isEmpty) {
      delai = parametres.delaiDefaut;
      details.add('Délai par défaut de l\'atelier : $delai j');
    } else {
      delai = connus.reduce((a, b) => a > b ? a : b);
      details.add('Délai du modèle : $delai j');
    }

    // 2. Quantité : + N jours par pièce supplémentaire.
    if (quantite > 1 && parametres.joursParPieceSupp > 0) {
      final supp = (quantite - 1) * parametres.joursParPieceSupp;
      delai += supp;
      details.add('${quantite - 1} pièce(s) en plus : +$supp j');
    }

    // Périodes de forte demande (Tabaski, Noël…).
    for (final p in periodes.where((p) => p.contient(dateDepart))) {
      delai += p.joursSupp;
      details.add('${p.libelle} : +${p.joursSupp} j');
    }

    // 3. Jours non travaillés sautés.
    DateTime compter(DateTime depart) =>
        delai <= 0 ? prochainJourOuvre(depart) : ajouterJoursOuvres(depart, delai);
    var date = compter(dateDepart);
    if (auPlusTot != null && date.isBefore(jour(auPlusTot))) {
      date = compter(auPlusTot);
      details.add('Mesures du ${formatDateCourte(dateDepart)} anciennes : '
          'délai compté à partir du ${formatDateCourte(auPlusTot)}');
    }

    // 4. Charge de l'atelier : premier jour ouvré libre.
    final capacite = parametres.capaciteJour;
    if (capacite > 0) {
      final initiale = date;
      var garde = 0;
      while ((livraisonsPrevues[date] ?? 0) >= capacite && garde++ < 366) {
        date = ajouterJoursOuvres(date, 1);
      }
      if (date != initiale) {
        details.add('Atelier complet le ${formatDateCourte(initiale)} : date décalée');
      }
    }

    return PropositionDate(date: date, delaiJoursOuvres: delai, details: details);
  }

  /// Avertissements pour une date choisie à la main (jamais bloquants).
  List<String> avertissementsDateManuelle(
    DateTime manuelle, {
    DateTime? dateCalculee,
    Map<DateTime, int> livraisonsPrevues = const {},
  }) {
    final d = jour(manuelle);
    return [
      if (dateCalculee != null && d.isBefore(jour(dateCalculee)))
        'Date plus tôt que la date conseillée (${formatDateCourte(dateCalculee)}).',
      if (!estJourOuvre(d)) 'Ce jour n\'est pas un jour de travail de l\'atelier.',
      if (parametres.capaciteJour > 0 &&
          (livraisonsPrevues[d] ?? 0) >= parametres.capaciteJour)
        'L\'atelier a déjà ${livraisonsPrevues[d]} livraison(s) prévue(s) ce jour.',
    ];
  }
}
