import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/format.dart';
import '../../core/icons/app_icons.dart';
import '../../models/client.dart';
import '../../models/rendez_vous.dart';
import '../../providers.dart';
import '../clients/choix_client_screen.dart';
import '../commandes/commande_tile.dart';
import 'calendrier_charge.dart';

/// Livraisons et rendez-vous des 60 prochains jours, en liste ou calendrier mensuel.
class AgendaScreen extends ConsumerStatefulWidget {
  const AgendaScreen({super.key});

  @override
  ConsumerState<AgendaScreen> createState() => _AgendaScreenState();
}

class _AgendaScreenState extends ConsumerState<AgendaScreen> {
  static const _horizon = 60;
  bool _vueCalendrier = false;

  @override
  Widget build(BuildContext context) {
    final agenda = ref.watch(agendaProvider(_horizon));
    final activite = ref.watch(activiteProvider);
    final retards = activite.value?.enRetard ?? const [];
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Agenda'),
        actions: [
          IconButton(
            tooltip: _vueCalendrier ? 'Vue liste' : 'Vue calendrier',
            icon: Icon(_vueCalendrier ? Icons.view_list_outlined : Icons.calendar_month_outlined),
            onPressed: () => setState(() => _vueCalendrier = !_vueCalendrier),
          ),
        ],
      ),
      body: _vueCalendrier
          ? const CalendrierCharge()
          : agenda.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Erreur : $e')),
              data: (jours) {
                if (jours.isEmpty && retards.isEmpty) {
                  return const Center(
                    child: Text(
                      'Rien de prévu pour les prochaines semaines.',
                      textAlign: TextAlign.center,
                    ),
                  );
                }
                return ListView(
                  padding: const EdgeInsets.only(bottom: 96),
                  children: [
                    if (retards.isNotEmpty) ...[
                      _EnTete('En retard (${retards.length})', couleur: theme.colorScheme.error),
                      for (final c in retards) CommandeTile(commande: c),
                    ],
                    for (final j in jours) ...[
                      _EnTete(formatJourRelatif(j.jour)),
                      for (final r in j.rendezVous) RdvTile(rdv: r),
                      for (final c in j.livraisons) CommandeTile(commande: c),
                    ],
                  ],
                );
              },
            ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'fab_agenda',
        onPressed: () => nouveauRendezVous(context, ref),
        icon: const Icon(AppIcons.addSimple),
        label: const Text('Rendez-vous'),
      ),
    );
  }
}

class _EnTete extends StatelessWidget {
  const _EnTete(this.texte, {this.couleur});

  final String texte;
  final Color? couleur;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text(
          texte,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(color: couleur),
        ),
      );
}

class RdvTile extends ConsumerWidget {
  const RdvTile({super.key, required this.rdv, this.afficherDate = false});

  final RendezVous rdv;
  final bool afficherDate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fait = rdv.statut == 'fait';
    final titre = afficherDate
        ? '${formatJourRelatif(rdv.dateHeure)} · ${formatHeure(rdv.dateHeure)}'
        : '${formatHeure(rdv.dateHeure)} · ${rdv.clientNom}';
    return ListTile(
      leading: CircleAvatar(
        child: Icon(switch (rdv.type) {
          'essayage' => AppIcons.fitting,
          'mesure' => AppIcons.measures,
          _ => AppIcons.calendar,
        }),
      ),
      title: Text(
        titre,
        style: fait ? const TextStyle(decoration: TextDecoration.lineThrough) : null,
      ),
      subtitle: Text([rdv.libelleType, if (rdv.note.isNotEmpty) rdv.note].join(' · ')),
      trailing: PopupMenuButton<String>(
        onSelected: (a) async {
          final repo = ref.read(rdvRepositoryProvider);
          switch (a) {
            case 'fait':
              await repo.changerStatut(rdv.id!, fait ? 'prevu' : 'fait');
            case 'appeler':
              await launchUrl(Uri(scheme: 'tel', path: rdv.clientTelephone));
            case 'supprimer':
              await repo.supprimer(rdv.id!);
          }
          rafraichirCommandes(ref);
        },
        itemBuilder: (_) => [
          PopupMenuItem(value: 'fait', child: Text(fait ? 'Remettre à faire' : 'Marquer comme fait')),
          if (rdv.clientTelephone.isNotEmpty)
            const PopupMenuItem(value: 'appeler', child: Text('Appeler le client')),
          if (ref.read(peutSupprimerProvider))
            const PopupMenuItem(value: 'supprimer', child: Text('Supprimer')),
        ],
      ),
    );
  }
}

/// Ajoute un rendez-vous ; [client] évite l'étape de choix du client.
Future<void> nouveauRendezVous(BuildContext context, WidgetRef ref, {Client? client}) async {
  final choisi = client ??
      await Navigator.push<Client>(
        context,
        MaterialPageRoute(builder: (_) => const ChoixClientScreen()),
      );
  if (choisi == null || !context.mounted) return;
  final rdv = await showDialog<RendezVous>(
    context: context,
    builder: (_) => _RdvDialog(client: choisi),
  );
  if (rdv == null) return;
  await ref.read(rdvRepositoryProvider).enregistrer(rdv);
  rafraichirCommandes(ref);
}

class _RdvDialog extends StatefulWidget {
  const _RdvDialog({required this.client});

  final Client client;

  @override
  State<_RdvDialog> createState() => _RdvDialogState();
}

class _RdvDialogState extends State<_RdvDialog> {
  String _type = 'essayage';
  DateTime _jour = jour(DateTime.now().add(const Duration(days: 1)));
  TimeOfDay _heure = const TimeOfDay(hour: 10, minute: 0);
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Rendez-vous · ${widget.client.nomComplet}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'Type'),
              items: [
                for (final e in typesRdv.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => _type = v!),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.calendar_today),
              label: Text(formatDate(_jour)),
              onPressed: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _jour,
                  firstDate: jour(DateTime.now()),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                );
                if (d != null) setState(() => _jour = d);
              },
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.schedule),
              label: Text(_heure.format(context)),
              onPressed: () async {
                final h = await showTimePicker(context: context, initialTime: _heure);
                if (h != null) setState(() => _heure = h);
              },
            ),
            const SizedBox(height: 12),
            TextField(controller: _note, decoration: const InputDecoration(labelText: 'Note')),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            RendezVous(
              clientId: widget.client.id!,
              type: _type,
              dateHeure: DateTime(_jour.year, _jour.month, _jour.day, _heure.hour, _heure.minute),
              note: _note.text.trim(),
            ),
          ),
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}
