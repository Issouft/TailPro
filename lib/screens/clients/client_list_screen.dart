import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/icons/app_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../models/commande.dart';
import '../../models/suivi_client.dart';
import '../../providers.dart';
import '../../services/photos.dart';
import 'client_detail_screen.dart';
import 'client_form_screen.dart';

class ClientListScreen extends ConsumerStatefulWidget {
  const ClientListScreen({super.key});

  @override
  ConsumerState<ClientListScreen> createState() => _ClientListScreenState();
}

class _ClientListScreenState extends ConsumerState<ClientListScreen> {
  String _recherche = '';

  Future<void> _nouveauClient() async {
    final id = await Navigator.push<int>(
      context,
      MaterialPageRoute(builder: (_) => const ClientFormScreen()),
    );
    if (id != null && mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ClientDetailScreen(clientId: id)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final clients = ref.watch(clientsProvider(_recherche));
    final suivis = ref.watch(suiviClientsProvider).value ?? const <int, SuiviClient>{};
    return Scaffold(
      appBar: AppBar(
        title: const Text('Clients'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(72),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Nom ou téléphone',
                prefixIcon: const Icon(AppIcons.search),
                isDense: true,
                filled: true,
                fillColor: Theme.of(context).colorScheme.surfaceContainerHigh,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(28),
                  borderSide: BorderSide(color: Theme.of(context).colorScheme.outline),
                ),
              ),
              onChanged: (t) => setState(() => _recherche = t),
            ),
          ),
        ),
      ),
      body: clients.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Erreur : $e')),
        data: (liste) {
          if (liste.isEmpty) {
            return Center(
              child: Text(_recherche.isEmpty
                  ? 'Aucun client.\nAppuyez sur + pour en ajouter un.'
                  : 'Aucun client trouvé.',
                  textAlign: TextAlign.center),
            );
          }
          return ListView.separated(
            itemCount: liste.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final c = liste[i];
              final suivi = suivis[c.id];
              return ListTile(
                leading: AvatarClient(initiales: c.initiales, photo: c.photo),
                title: Text(c.nomComplet),
                subtitle: Text([
                  c.telephone,
                  c.quartier,
                  if (suivi != null && suivi.enCours > 1) '${suivi.enCours} commandes en cours',
                ].where((s) => s.isNotEmpty).join(' · ')),
                trailing: suivi == null ? null : BadgeStatut(suivi: suivi),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => ClientDetailScreen(clientId: c.id!)),
                ),
              );
            },
          );
        },
      ),
      // Tags distincts : les onglets vivent ensemble dans un IndexedStack.
      floatingActionButton: FloatingActionButton.large(
        heroTag: 'fab_clients',
        onPressed: _nouveauClient,
        tooltip: 'Nouveau client',
        child: const Icon(AppIcons.personAdd),
      ),
    );
  }
}

/// Étiquette colorée du statut des commandes d'un client.
class BadgeStatut extends StatelessWidget {
  const BadgeStatut({super.key, required this.suivi});

  final SuiviClient suivi;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final p = context.palette;
    final (fond, texte) = suivi.enRetard
        ? (p.dangerBg, p.danger)
        : switch (suivi.statut) {
            StatutCommande.enCours => (p.primarySurface, p.primary),
            StatutCommande.prete => (p.successBg, p.success),
            StatutCommande.livree => (cs.secondaryContainer, cs.onSecondaryContainer),
            StatutCommande.annulee => (cs.surfaceContainerHighest, p.textMuted),
          };
    final icone = suivi.enRetard
        ? AppIcons.warning
        : switch (suivi.statut) {
            StatutCommande.enCours => AppIcons.sewing,
            StatutCommande.prete => AppIcons.ready,
            StatutCommande.livree => AppIcons.doneAll,
            StatutCommande.annulee => AppIcons.cancelled,
          };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: fond, borderRadius: BorderRadius.circular(12)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icone, size: 16, color: texte),
          const SizedBox(width: 4),
          Text(
            suivi.enRetard ? 'En retard' : suivi.statut.libelle,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(color: texte),
          ),
        ],
      ),
    );
  }
}
