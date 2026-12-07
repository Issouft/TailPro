import '../core/format.dart';
import 'commande.dart';

/// Où en sont les commandes d'un client, résumé en un seul statut pour la liste.
class SuiviClient {
  const SuiviClient({required this.statut, this.enCours = 0, this.enRetard = false});

  /// Statut affiché : celui qui demande le plus l'attention de l'atelier.
  final StatutCommande statut;

  /// Nombre de commandes pas encore livrées (ni annulées).
  final int enCours;

  /// Au moins une commande pas encore livrée a dépassé sa date de livraison.
  final bool enRetard;

  /// Ordre de priorité : prête (le client peut passer) > en couture,
  /// puis livrée quand tout est livré, et annulée s'il n'y a que des annulations.
  static const _priorite = [
    StatutCommande.prete,
    StatutCommande.enCours,
    StatutCommande.livree,
    StatutCommande.annulee,
  ];

  /// Résume les commandes d'un client (statut, date de livraison) ; null s'il n'en a aucune.
  static SuiviClient? depuis(List<(StatutCommande, DateTime)> commandes, DateTime aujourdhui) {
    if (commandes.isEmpty) return null;
    final j = jour(aujourdhui);
    final actives = commandes.where((c) => !c.$1.termine).toList();
    final statut = _priorite.firstWhere((s) => commandes.any((c) => c.$1 == s));
    return SuiviClient(
      statut: statut,
      enCours: actives.length,
      enRetard: actives.any((c) => c.$2.isBefore(j)),
    );
  }
}
