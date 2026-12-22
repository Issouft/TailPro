import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/format.dart';
import '../core/icons/app_icons.dart';
import '../models/commande.dart';
import '../models/utilisateur.dart';
import '../providers.dart';
import '../services/finances.dart';
import '../services/photos.dart';
import 'agenda/agenda_screen.dart';
import 'clients/client_detail_screen.dart';
import 'clients/client_form_screen.dart';
import 'commandes/commande_list_screen.dart';
import 'commandes/commande_tile.dart';
import 'commandes/scanner_qr_screen.dart';
import 'equipe/equipe_screen.dart';
import 'finances/finances_screen.dart';
import 'parametres/parametres_screen.dart';
import 'securite/porte_entree.dart';

/// Tableau de bord principal : KPIs du jour, finances du mois (admin),
/// actions rapides, retards, rendez-vous et livraisons du jour.
class AccueilScreen extends ConsumerWidget {
  const AccueilScreen({super.key, required this.allerA});

  /// Change d'onglet (1 : clients, 2 : commandes, 3 : agenda, 4 : modèles).
  final ValueChanged<int> allerA;

  Future<void> _nouveauClient(BuildContext context) async {
    final id = await Navigator.push<int>(
      context,
      MaterialPageRoute(builder: (_) => const ClientFormScreen()),
    );
    if (id != null && context.mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ClientDetailScreen(clientId: id)),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parametres = ref.watch(parametresProvider);
    final clients = ref.watch(clientsProvider(''));
    final activite = ref.watch(activiteProvider);
    final voirFinances = ref.watch(peutVoirFinancesProvider);
    final peutParametres = ref.watch(peutGererParametresProvider);
    final peutEquipe = ref.watch(peutGererEquipeProvider);
    final cloudActif = ref.watch(cloudAuthActiveProvider);
    final etatSynchro = ref.watch(etatSynchroLocalProvider).value;
    final syncUi = ref.watch(syncControllerProvider);
    final bilanMois = voirFinances ? ref.watch(financesProvider(PeriodeFinances.mois)) : null;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final session = ref.watch(sessionProvider);
    final verrou = verrouActif(ref.watch(utilisateursProvider).value ?? const []);
    final logo = parametres.value?.logo;

    List<Widget> sectionCommandes(
      String titre,
      List<Commande> liste, {
      Color? couleur,
      String? vide,
    }) =>
        [
          const SizedBox(height: 16),
          Text(
            '$titre (${liste.length})',
            style: theme.textTheme.titleMedium?.copyWith(color: couleur),
          ),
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
          if (cloudActif && (etatSynchro?.estRattache ?? false))
            IconButton(
              tooltip: syncUi.enCours
                  ? 'Synchronisation en cours…'
                  : (syncUi.enAttente > 0
                      ? 'Synchroniser (${syncUi.enAttente} en attente)'
                      : 'Synchronisé'),
              icon: syncUi.enCours
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Badge(
                      isLabelVisible: syncUi.enAttente > 0,
                      label: Text('${syncUi.enAttente}'),
                      child: Icon(
                        syncUi.erreur != null
                            ? Icons.cloud_off_outlined
                            : Icons.cloud_done_outlined,
                      ),
                    ),
              onPressed: syncUi.enCours
                  ? null
                  : () => ref.read(syncControllerProvider.notifier).synchroniser(),
            ),
          if (cloudActif && peutEquipe)
            IconButton(
              tooltip: 'Équipe et QR code',
              icon: const Icon(Icons.group_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const EquipeScreen()),
              ),
            ),
          if (verrou && session != null)
            PopupMenuButton<String>(
              tooltip: 'Compte',
              icon: const Icon(AppIcons.account),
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
                    leading: Icon(AppIcons.lock),
                    title: Text('Verrouiller / changer d\'utilisateur'),
                  ),
                ),
              ],
            ),
          if (peutParametres)
            IconButton(
              tooltip: 'Paramètres',
              icon: const Icon(AppIcons.settings),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ParametresScreen()),
              ),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          rafraichirCommandes(ref);
          ref.invalidate(clientsProvider);
          await Future.wait([
            ref.read(activiteProvider.future),
            ref.read(clientsProvider('').future),
            if (voirFinances) ref.read(financesProvider(PeriodeFinances.mois).future),
          ]);
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // En-tête date + logo atelier + compteur clients
            Row(
              children: [
                if (logo != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: PhotoLocale(logo, taille: 44, icone: Icons.storefront_outlined),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(formatDate(DateTime.now()), style: theme.textTheme.titleMedium),
                      Text(
                        '${clients.value?.length ?? '…'} clients enregistrés',
                        style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Grille KPI du jour (2x2)
            activite.when(
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => Text('Erreur : $e'),
              data: (a) => Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _KpiDashboard(
                          libelle: 'En couture',
                          valeur: '${a.nbEnCours}',
                          icone: Icons.content_cut,
                          couleur: cs.primary,
                          onTap: () => allerA(2),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _KpiDashboard(
                          libelle: 'Prêtes',
                          valeur: '${a.pretes.length}',
                          icone: Icons.check_circle_outline,
                          couleur: Colors.green.shade700,
                          onTap: () => allerA(2),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _KpiDashboard(
                          libelle: 'En retard',
                          valeur: '${a.enRetard.length}',
                          icone: Icons.warning_amber,
                          couleur: a.enRetard.isNotEmpty ? cs.error : cs.onSurfaceVariant,
                          onTap: () => allerA(3),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _KpiDashboard(
                          libelle: 'RDV du jour',
                          valeur: '${a.nbRdvsPrevusAujourdhui}',
                          icone: AppIcons.calendar,
                          couleur: cs.tertiary,
                          onTap: () => allerA(3),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Action principale + raccourcis rapides
            FilledButton.icon(
              onPressed: () => nouvelleCommande(context),
              icon: const Icon(AppIcons.add),
              label: const Text('Nouvelle commande'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _ActionRapide(
                    icone: Icons.person_add_outlined,
                    texte: 'Client',
                    onTap: () => _nouveauClient(context),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _ActionRapide(
                    icone: AppIcons.calendar,
                    texte: 'RDV',
                    onTap: () => nouveauRendezVous(context, ref),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _ActionRapide(
                    icone: Icons.qr_code_scanner,
                    texte: 'Scanner QR',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const ScannerQrScreen()),
                    ),
                  ),
                ),
              ],
            ),

            // Aperçu financier du mois (si permission voirFinances)
            if (voirFinances) ...[
              const SizedBox(height: 12),
              Card(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const FinancesScreen()),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Icon(AppIcons.finances, size: 20, color: cs.primary),
                                const SizedBox(width: 8),
                                Text('Finances du mois', style: theme.textTheme.titleSmall),
                              ],
                            ),
                            const Icon(AppIcons.arrowNext, size: 16),
                          ],
                        ),
                        const SizedBox(height: 10),
                        if (bilanMois != null && bilanMois.hasValue)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              _MiniMontant(
                                libelle: 'CA',
                                valeur: formatFcfa(bilanMois.value!.chiffreAffaires),
                              ),
                              _MiniMontant(
                                libelle: 'Encaissé',
                                valeur: formatFcfa(bilanMois.value!.encaisse),
                                couleur: Colors.green.shade700,
                              ),
                              _MiniMontant(
                                libelle: 'Reste',
                                valeur: formatFcfa(bilanMois.value!.resteAEncaisser),
                                couleur: bilanMois.value!.resteAEncaisser > 0 ? cs.error : null,
                              ),
                            ],
                          )
                        else
                          const LinearProgressIndicator(),
                      ],
                    ),
                  ),
                ),
              ),
            ],

            // Activité opérationnelle du jour
            ...activite.when(
              loading: () => const [],
              error: (_, _) => const [],
              data: (a) => [
                if (a.enRetard.isNotEmpty)
                  ...sectionCommandes('En retard', a.enRetard, couleur: cs.error),
                if (a.rdvsAujourdhui.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Rendez-vous du jour (${a.rdvsAujourdhui.length})',
                    style: theme.textTheme.titleMedium,
                  ),
                  Card(
                    child: Column(
                      children: [for (final r in a.rdvsAujourdhui) RdvTile(rdv: r)],
                    ),
                  ),
                ],
                ...sectionCommandes(
                  'Livraisons du jour',
                  a.aujourdhui,
                  vide: 'Aucune livraison prévue aujourd\'hui.',
                ),
                if (a.pretes.isNotEmpty) ...sectionCommandes('Prêtes, à remettre', a.pretes),
              ],
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

class _KpiDashboard extends StatelessWidget {
  const _KpiDashboard({
    required this.libelle,
    required this.valeur,
    required this.icone,
    required this.couleur,
    required this.onTap,
  });

  final String libelle;
  final String valeur;
  final IconData icone;
  final Color couleur;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: couleur.withValues(alpha: 0.12),
                child: Icon(icone, size: 20, color: couleur),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      valeur,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: couleur,
                      ),
                    ),
                    Text(
                      libelle,
                      style: theme.textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionRapide extends StatelessWidget {
  const _ActionRapide({required this.icone, required this.texte, required this.onTap});

  final IconData icone;
  final String texte;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icone, size: 22, color: Theme.of(context).colorScheme.primary),
                const SizedBox(height: 4),
                Text(
                  texte,
                  style: Theme.of(context).textTheme.labelMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      );
}

class _MiniMontant extends StatelessWidget {
  const _MiniMontant({required this.libelle, required this.valeur, this.couleur});

  final String libelle;
  final String valeur;
  final Color? couleur;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Trois montants côte à côte sur 360 points de large (Galaxy A05) : chacun
    // prend un tiers et rapetisse s'il le faut, au lieu de déborder.
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(libelle, style: theme.textTheme.labelSmall),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              valeur,
              maxLines: 1,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.bold,
                color: couleur,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
