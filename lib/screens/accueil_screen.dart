import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/format.dart';
import '../models/commande.dart';
import '../models/utilisateur.dart';
import '../providers.dart';
import 'atelier/atelier_screen.dart';
import 'securite/porte_entree.dart';
import 'commandes/commande_list_screen.dart';
import 'commandes/commande_tile.dart';
import 'parametres/parametres_screen.dart';

/// Tableau de bord : livraisons du jour, retards, commandes prêtes.
class AccueilScreen extends ConsumerWidget {
  const AccueilScreen({super.key, required this.allerA});

  /// Change d'onglet (1 : clients, 2 : commandes, 3 : agenda).
  final ValueChanged<int> allerA;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parametres = ref.watch(parametresProvider);
    final clients = ref.watch(clientsProvider(''));
    final activite = ref.watch(activiteProvider);
    final theme = Theme.of(context);
    final session = ref.watch(sessionProvider);
    final verrou = verrouActif(ref.watch(utilisateursProvider).value ?? const []);

    List<Widget> section(String titre, List<Commande> liste, {Color? couleur, String? vide}) => [
          const SizedBox(height: 16),
          Text('$titre (${liste.length})', style: theme.textTheme.titleMedium?.copyWith(color: couleur)),
          if (liste.isEmpty && vide != null)
            Padding(padding: const EdgeInsets.only(top: 4), child: Text(vide)),
          if (liste.isNotEmpty)
            Card(
              child: Column(children: [for (final c in liste) CommandeTile(commande: c)]),
            ),
        ];

    return Scaffold(
      appBar: AppBar(
        title: Text(parametres.value?.nomAtelier ?? 'Tail Pro'),
        actions: [
          if (verrou && session != null)
            PopupMenuButton<String>(
              tooltip: 'Compte',
              icon: const Icon(Icons.account_circle_outlined),
              onSelected: (_) => verrouiller(context, ref),
              itemBuilder: (_) => [
                PopupMenuItem(
                  enabled: false,
                  child: Text('${session.nom} · ${session.libelleRole}'),
                ),
                const PopupMenuItem(
                  value: 'verrouiller',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.lock_outline),
                    title: Text('Verrouiller / changer d\'utilisateur'),
                  ),
                ),
              ],
            ),
          // Téléphone d'employé : pas de paramètres, mais l'atelier reste visible.
          if (ref.watch(telephoneEmployeProvider))
            IconButton(
              tooltip: 'Atelier en ligne',
              icon: const Icon(Icons.cloud_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AtelierScreen()),
              ),
            )
          else if (ref.watch(estAdminProvider))
            IconButton(
              tooltip: 'Paramètres',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ParametresScreen()),
              ),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => rafraichirCommandes(ref),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(formatDate(DateTime.now()), style: theme.textTheme.titleMedium),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => nouvelleCommande(context),
              icon: const Icon(Icons.add),
              label: const Text('Nouvelle commande'),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _Raccourci(
                    icone: Icons.people,
                    texte: '${clients.value?.length ?? '…'} clients',
                    onTap: () => allerA(1),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _Raccourci(
                    icone: Icons.calendar_month,
                    texte: 'Agenda',
                    onTap: () => allerA(3),
                  ),
                ),
              ],
            ),
            ...activite.when(
              loading: () => [const SizedBox(height: 24), const LinearProgressIndicator()],
              error: (e, _) => [Text('Erreur : $e')],
              data: (a) => [
                if (a.enRetard.isNotEmpty)
                  ...section('En retard', a.enRetard, couleur: theme.colorScheme.error),
                ...section('Livraisons du jour', a.aujourdhui, vide: 'Aucune livraison prévue aujourd\'hui.'),
                if (a.pretes.isNotEmpty) ...section('Prêtes, à remettre', a.pretes),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Raccourci extends StatelessWidget {
  const _Raccourci({required this.icone, required this.texte, required this.onTap});

  final IconData icone;
  final String texte;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(icone, size: 28),
                const SizedBox(width: 12),
                Expanded(child: Text(texte, style: Theme.of(context).textTheme.titleSmall)),
              ],
            ),
          ),
        ),
      );
}
