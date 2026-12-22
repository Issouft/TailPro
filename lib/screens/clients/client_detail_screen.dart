import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/format.dart';
import '../../core/icons/app_icons.dart';
import '../../models/client.dart';
import '../../models/commande.dart';
import '../../models/mesure.dart';
import '../../providers.dart';
import '../../services/documents_pdf.dart';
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

  Future<void> _exporterMesures(BuildContext context, WidgetRef ref, PriseMesure prise) async {
    final choix = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(AppIcons.pdf),
              title: const Text('Partager la fiche de mesures (PDF)'),
              onTap: () => Navigator.pop(ctx, 'partager'),
            ),
            ListTile(
              leading: const Icon(AppIcons.print),
              title: const Text('Imprimer / Aperçu PDF'),
              onTap: () => Navigator.pop(ctx, 'imprimer'),
            ),
          ],
        ),
      ),
    );
    if (choix == null || !context.mounted) return;
    try {
      final parametres = await ref.read(parametresRepositoryProvider).lire();
      final bytes = await DocumentsPdf.genererFicheMesures(
        client: client,
        prise: prise,
        parametres: parametres,
      );
      final nom = 'mesures_${client.id ?? 'client'}_${isoJour(prise.date)}.pdf';
      if (choix == 'imprimer') {
        await DocumentsPdf.imprimerPdf(bytes: bytes, nomDocument: nom);
      } else {
        await DocumentsPdf.partagerPdf(
          bytes: bytes,
          nomFichier: nom,
          sujet: 'Fiche de mesures · ${client.nomComplet}',
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Impossible de générer la fiche PDF : $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historique = ref.watch(historiqueMesuresProvider(client.id!));
    final commandes = ref.watch(commandesClientProvider(client.id!));
    final rdvs = ref.watch(rdvsClientProvider(client.id!));
    final voirFinances = ref.watch(peutVoirFinancesProvider);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final aTel = client.telephone.isNotEmpty;

    final listeCmds = commandes.value ?? const <Commande>[];
    final valides = listeCmds.where((c) => c.statut != StatutCommande.annulee).toList();
    final enCours = valides.where((c) => !c.statut.termine).length;
    final resteTotal = valides.fold<int>(0, (acc, c) => acc + (c.reste > 0 ? c.reste : 0));
    final listeRdvs = rdvs.value ?? const [];
    final rdvsPrevus = listeRdvs.where((r) => r.statut == 'prevu').length;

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
              if (ref.read(peutSupprimerProvider))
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
                    Text('${client.sexe == 'H' ? 'Homme' : 'Femme'} · Client depuis ${formatDateCourte(client.creeLe)}'),
                    if (client.archive)
                      const Chip(label: Text('Archivé'), visualDensity: VisualDensity.compact),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _ResumeChiffre(
                    libelle: 'Commandes',
                    valeur: enCours > 0 ? '${valides.length} ($enCours)' : '${valides.length}',
                  ),
                  _ResumeChiffre(libelle: 'RDV prévus', valeur: '$rdvsPrevus'),
                  if (voirFinances)
                    _ResumeChiffre(
                      libelle: resteTotal > 0 ? 'Reste dû' : 'Solde',
                      valeur: resteTotal > 0 ? formatFcfa(resteTotal) : 'Soldé',
                      couleur: resteTotal > 0 ? cs.error : Colors.green.shade700,
                    ),
                ],
              ),
            ),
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
                    icon: const Icon(AppIcons.phone),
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
                    icon: const Icon(AppIcons.whatsapp),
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
                  icon: const Icon(AppIcons.addSimple),
                  label: const Text('Nouvelle commande'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => nouveauRendezVous(context, ref, client: client),
                  icon: const Icon(AppIcons.calendar),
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Rendez-vous (${listeRdvs.length})', style: theme.textTheme.titleLarge),
              TextButton.icon(
                onPressed: () => nouveauRendezVous(context, ref, client: client),
                icon: const Icon(AppIcons.addSimple, size: 18),
                label: const Text('Ajouter'),
              ),
            ],
          ),
          rdvs.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => Text('Erreur : $e'),
            data: (liste) => liste.isEmpty
                ? const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text('Aucun rendez-vous enregistré.'),
                  )
                : Card(
                    margin: const EdgeInsets.only(top: 4),
                    child: Column(
                      children: [
                        for (final r in liste) RdvTile(rdv: r, afficherDate: true),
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
                  icon: const Icon(AppIcons.measures),
                  label: Text(prises.isEmpty ? 'Prendre les mesures' : 'Nouvelle prise de mesures'),
                ),
                const SizedBox(height: 16),
                if (prises.isEmpty)
                  const Text('Aucune mesure enregistrée.')
                else ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TableauMesures(prise: prises.first),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: () => _exporterMesures(context, ref, prises.first),
                              icon: const Icon(AppIcons.pdf),
                              label: const Text('Fiche PDF'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (prises.length > 1) ...[
                    const SizedBox(height: 16),
                    Text('Historique', style: theme.textTheme.titleMedium),
                    for (final p in prises.skip(1))
                      ExpansionTile(
                        title: Text(formatDate(p.date)),
                        subtitle: Text(
                          '${libellesGabarit[p.gabarit]} · ${p.libelleTypeVetement} · ${p.valeurs.length} mesures',
                        ),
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

class _ResumeChiffre extends StatelessWidget {
  const _ResumeChiffre({required this.libelle, required this.valeur, this.couleur});

  final String libelle;
  final String valeur;
  final Color? couleur;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Text(
          valeur,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
            color: couleur,
          ),
        ),
        Text(libelle, style: theme.textTheme.bodySmall),
      ],
    );
  }
}
