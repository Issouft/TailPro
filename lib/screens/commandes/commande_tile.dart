import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../models/commande.dart';
import '../../providers.dart';
import 'commande_detail_screen.dart';

/// Ligne de commande réutilisée dans les listes (commandes, accueil, agenda, fiche client).
class CommandeTile extends ConsumerWidget {
  const CommandeTile({super.key, required this.commande, this.afficherClient = true});

  final Commande commande;
  final bool afficherClient;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = commande;
    final theme = Theme.of(context);
    final retard = c.enRetard(DateTime.now());
    final ouvrage = c.modelesNoms.isNotEmpty
        ? c.modelesNoms
        : (c.photosModele.isNotEmpty ? 'Modèle en photo' : '');
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: retard ? theme.colorScheme.errorContainer : null,
        child: Icon(switch (c.statut) {
          StatutCommande.enCours => Icons.content_cut,
          StatutCommande.prete => Icons.check_circle_outline,
          StatutCommande.livree => Icons.done_all,
          StatutCommande.annulee => Icons.block,
        }),
      ),
      title: Text(afficherClient ? c.clientNom : (ouvrage.isEmpty ? 'Commande n° ${c.id}' : ouvrage)),
      subtitle: Text([
        if (afficherClient && ouvrage.isNotEmpty) ouvrage,
        '${c.statut.libelle} · ${formatJourRelatif(c.dateRdv)}',
        if (c.reste > 0 && c.statut != StatutCommande.annulee && ref.watch(estAdminProvider))
          'Reste ${formatFcfa(c.reste)}',
      ].join('\n')),
      isThreeLine: afficherClient && ouvrage.isNotEmpty,
      trailing: retard
          ? Icon(Icons.warning_amber, color: theme.colorScheme.error)
          : const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => CommandeDetailScreen(commandeId: c.id!)),
      ),
    );
  }
}
