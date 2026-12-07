import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/format.dart';
import '../../models/client.dart';
import '../../models/mesure.dart';
import '../../providers.dart';
import '../../services/photos.dart';
import '../agenda/agenda_screen.dart';
import '../commandes/commande_list_screen.dart';
import '../commandes/commande_tile.dart';
import '../mesures/saisie_mesures_screen.dart';
import '../mesures/tableau_mesures.dart';
import 'client_form_screen.dart';

/// Fiche client : coordonnées, dernières mesures, historique (§8).
class ClientDetailScreen extends ConsumerWidget {
  const ClientDetailScreen({super.key, required this.clientId});

  final int clientId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = ref.watch(clientProvider(clientId));
    return client.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: Center(child: Text('Erreur : $e'))),
      data: (c) => c == null
          ? const Scaffold(body: Center(child: Text('Client introuvable')))
          : _Fiche(client: c),
    );
  }
}

class _Fiche extends ConsumerWidget {
  const _Fiche({required this.client});

  final Client client;

  Future<void> _ouvrir(BuildContext context, Uri uri) async {
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Impossible d\'ouvrir l\'application')));
    }
  }

  Future<void> _menu(BuildContext context, WidgetRef ref, String action) async {
    final repo = ref.read(clientRepositoryProvider);
    switch (action) {
      case 'modifier':
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ClientFormScreen(client: client)),
        );
      case 'archiver':
        await repo.archiver(client.id!, !client.archive);
        rafraichirClients(ref, client.id);
      case 'supprimer':
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Supprimer ce client ?'),
            content: const Text('Ses mesures et commandes seront aussi supprimées. '
                'Cette action est définitive.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Supprimer'),
              ),
            ],
          ),
        );
        if (ok == true) {
          await repo.supprimer(client.id!);
          ref.invalidate(clientsProvider);
          rafraichirCommandes(ref);
          if (context.mounted) Navigator.pop(context);
        }
    }
  }

  Future<void> _prendreMesures(BuildContext context, PriseMesure? derniere) =>
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => SaisieMesuresScreen(client: client, precedente: derniere),
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historique = ref.watch(historiqueMesuresProvider(client.id!));
    final commandes = ref.watch(commandesClientProvider(client.id!));
    final theme = Theme.of(context);
    final aTel = client.telephone.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(client.nomComplet),
        actions: [
          PopupMenuButton<String>(
            onSelected: (a) => _menu(context, ref, a),
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'modifier', child: Text('Modifier')),
              PopupMenuItem(
                value: 'archiver',
                child: Text(client.archive ? 'Désarchiver' : 'Archiver'),
              ),
              if (ref.read(estAdminProvider))
                const PopupMenuItem(value: 'supprimer', child: Text('Supprimer')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: client.photo == null ? null : () => voirPhoto(context, client.photo!),
                child: AvatarClient(initiales: client.initiales, photo: client.photo, rayon: 32),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (aTel) Text(client.telephone, style: theme.textTheme.titleMedium),
                    if (client.quartier.isNotEmpty) Text(client.quartier),
                    Text(client.sexe == 'H' ? 'Homme' : 'Femme'),
                    if (client.archive)
                      const Chip(label: Text('Archivé'), visualDensity: VisualDensity.compact),
                  ],
                ),
              ),
            ],
          ),
          if (client.note.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(client.note, style: theme.textTheme.bodyMedium),
          ],
          if (aTel) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _ouvrir(context, Uri(scheme: 'tel', path: client.telephone)),
                    icon: const Icon(Icons.call),
                    label: const Text('Appeler'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _ouvrir(
                      context,
                      Uri.parse('https://wa.me/${telephoneInternational(client.telephone)}'),
                    ),
                    icon: const Icon(Icons.chat),
                    label: const Text('WhatsApp'),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 24),
          Text('Commandes', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => nouvelleCommande(context, client: client),
                  icon: const Icon(Icons.add),
                  label: const Text('Nouvelle commande'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => nouveauRendezVous(context, ref, client: client),
                  icon: const Icon(Icons.event),
                  label: const Text('Rendez-vous'),
                ),
              ),
            ],
          ),
          commandes.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => Text('Erreur : $e'),
            data: (liste) => liste.isEmpty
                ? const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('Aucune commande.'),
                  )
                : Card(
                    margin: const EdgeInsets.only(top: 8),
                    child: Column(
                      children: [
                        for (final c in liste) CommandeTile(commande: c, afficherClient: false),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 24),
          Text('Mesures', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          historique.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => Text('Erreur : $e'),
            data: (prises) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  onPressed: () => _prendreMesures(context, prises.firstOrNull),
                  icon: const Icon(Icons.straighten),
                  label: Text(prises.isEmpty ? 'Prendre les mesures' : 'Nouvelle prise de mesures'),
                ),
                const SizedBox(height: 16),
                if (prises.isEmpty)
                  const Text('Aucune mesure enregistrée.')
                else ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: TableauMesures(prise: prises.first),
                    ),
                  ),
                  if (prises.length > 1) ...[
                    const SizedBox(height: 16),
                    Text('Historique', style: theme.textTheme.titleMedium),
                    for (final p in prises.skip(1))
                      ExpansionTile(
                        title: Text(formatDate(p.date)),
                        subtitle: Text('${libellesGabarit[p.gabarit]} · ${p.valeurs.length} mesures'),
                        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        expandedCrossAxisAlignment: CrossAxisAlignment.start,
                        children: [TableauMesures(prise: p)],
                      ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
