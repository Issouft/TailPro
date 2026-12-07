import '../core/format.dart';
import '../models/commande.dart';
import '../models/parametres.dart';
import '../models/rendez_vous.dart';

/// Une notification à programmer sur le téléphone.
class Rappel {
  const Rappel({required this.id, required this.quand, required this.titre, required this.corps});

  final int id;
  final DateTime quand;
  final String titre;
  final String corps;

  @override
  String toString() => 'Rappel($id, $quand, $titre)';
}

/// Nombre de jours programmés à l'avance. Les rappels sont recalculés à chaque
/// ouverture de l'appli et à chaque modification : la fenêtre avance avec eux.
const joursDeRappels = 14;

/// Calcule les rappels à venir, à partir de l'état actuel des commandes et des
/// rendez-vous. Fonction pure : aucune notification n'est envoyée ici.
///
/// - Un récapitulatif chaque matin à l'heure choisie, seulement les jours où il
///   y a quelque chose (livraisons, rendez-vous, commandes en retard). Les jours
///   de fermeture, seuls les livraisons et rendez-vous de ce jour le déclenchent.
/// - Un rappel avant chaque rendez-vous prévu.
List<Rappel> planifierRappels({
  required List<Commande> commandes,
  required List<RendezVous> rendezVous,
  required Parametres parametres,
  required DateTime maintenant,
  int nbJours = joursDeRappels,
}) {
  if (!parametres.notifActives) return const [];
  final rappels = <Rappel>[];
  final aujourdhui = jour(maintenant);
  final actives = commandes.where((c) => !c.statut.termine).toList();
  final rdvPrevus = rendezVous.where((r) => r.statut == 'prevu').toList()
    ..sort((a, b) => a.dateHeure.compareTo(b.dateHeure));

  for (var i = 0; i < nbJours; i++) {
    final j = DateTime(aujourdhui.year, aujourdhui.month, aujourdhui.day + i);
    final quand = j.add(Duration(minutes: parametres.notifHeure));
    if (!quand.isAfter(maintenant)) continue;

    final livraisons = actives.where((c) => jour(c.dateRdv) == j).toList();
    final rdvs = rdvPrevus.where((r) => jour(r.dateHeure) == j).toList();
    final ouvert = parametres.joursTravailles.contains(j.weekday) &&
        !parametres.joursFeries.contains(j);
    final retards = ouvert ? actives.where((c) => jour(c.dateRdv).isBefore(j)).toList() : <Commande>[];
    if (livraisons.isEmpty && rdvs.isEmpty && retards.isEmpty) continue;

    rappels.add(Rappel(
      id: 1000 + i,
      quand: quand,
      titre: [
        if (livraisons.isNotEmpty) _pluriel(livraisons.length, 'livraison', 'livraisons'),
        if (rdvs.isNotEmpty) _pluriel(rdvs.length, 'rendez-vous', 'rendez-vous'),
        if (retards.isNotEmpty) '${retards.length} en retard',
      ].join(' · '),
      corps: [
        if (livraisons.isNotEmpty) 'À livrer : ${_noms(livraisons.map((c) => c.clientNom))}',
        for (final r in rdvs) '${formatHeure(r.dateHeure)} ${r.libelleType} : ${r.clientNom}',
        if (retards.isNotEmpty) 'En retard : ${_noms(retards.map((c) => c.clientNom))}',
      ].join('\n'),
    ));
  }

  if (parametres.notifRdvMinutes > 0) {
    final fin = DateTime(aujourdhui.year, aujourdhui.month, aujourdhui.day + nbJours);
    for (final r in rdvPrevus) {
      if (r.id == null || !r.dateHeure.isBefore(fin)) continue;
      final quand = r.dateHeure.subtract(Duration(minutes: parametres.notifRdvMinutes));
      if (!quand.isAfter(maintenant)) continue;
      rappels.add(Rappel(
        id: 100000 + r.id!,
        quand: quand,
        titre: '${r.libelleType} à ${formatHeure(r.dateHeure)}',
        corps: [r.clientNom, if (r.note.isNotEmpty) r.note].join(' · '),
      ));
    }
  }
  return rappels;
}

String _pluriel(int n, String un, String plusieurs) => '$n ${n > 1 ? plusieurs : un}';

/// « Awa, Issa et 3 autres » : la notification reste courte.
String _noms(Iterable<String> noms) {
  final l = noms.toSet().toList();
  if (l.length <= 3) return l.join(', ');
  return '${l.take(3).join(', ')} et ${l.length - 3} autre${l.length - 3 > 1 ? 's' : ''}';
}
