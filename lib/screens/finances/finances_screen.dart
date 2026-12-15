import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/format.dart';
import '../../core/icons/app_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../models/commande.dart';
import '../../providers.dart';
import '../../services/documents_pdf.dart';
import '../../services/finances.dart';
import '../commandes/commande_detail_screen.dart';

/// Tableau de bord financier, statistiques et suivi des impayés (administrateur).
class FinancesScreen extends ConsumerStatefulWidget {
  const FinancesScreen({super.key});

  @override
  ConsumerState<FinancesScreen> createState() => _FinancesScreenState();
}

class _FinancesScreenState extends ConsumerState<FinancesScreen> {
  PeriodeFinances _periode = PeriodeFinances.mois;

  Future<void> _exporter(BuildContext context, BilanFinancier bilan, String format) async {
    try {
      final parametres = await ref.read(parametresRepositoryProvider).lire();
      final date = isoJour(DateTime.now());
      if (format == 'csv') {
        final csv = exporterCommandesCsv(bilan.commandesPeriode);
        await DocumentsPdf.partagerCsv(
          contenuCsv: csv,
          nomFichier: 'finances_${_periode.name}_$date.csv',
          sujet: 'Export commandes (${_periode.libelle}) · ${parametres.nomAtelier}',
        );
        return;
      }
      final bytes = await DocumentsPdf.genererBilanFinancier(
        bilan: bilan,
        periode: _periode,
        parametres: parametres,
      );
      await DocumentsPdf.partagerPdf(
        bytes: bytes,
        nomFichier: 'bilan_${_periode.name}_$date.pdf',
        sujet: 'Bilan financier (${_periode.libelle}) · ${parametres.nomAtelier}',
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Impossible d\'exporter : $e')));
      }
    }
  }

  Future<void> _relancerWhatsapp(BuildContext context, Commande c) async {
    final texte = 'Bonjour ${c.clientNom}, petit rappel concernant votre commande n° ${c.id} : '
        'il reste ${formatFcfa(c.reste)} à régler. Merci !';
    final uri = Uri.parse('https://wa.me/${telephoneInternational(c.clientTelephone)}'
        '?text=${Uri.encodeComponent(texte)}');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Impossible d\'ouvrir WhatsApp')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final bilanAsync = ref.watch(financesProvider(_periode));
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Finances & Impayés'),
        actions: [
          if (bilanAsync.value != null)
            PopupMenuButton<String>(
              tooltip: 'Exporter',
              onSelected: (f) => _exporter(context, bilanAsync.value!, f),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'pdf',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(AppIcons.pdf),
                    title: Text('Exporter le bilan (PDF)'),
                  ),
                ),
                PopupMenuItem(
                  value: 'csv',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(AppIcons.csv),
                    title: Text('Exporter les commandes (CSV)'),
                  ),
                ),
              ],
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => rafraichirCommandes(ref),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<PeriodeFinances>(
                segments: [
                  for (final p in PeriodeFinances.values)
                    ButtonSegment(value: p, label: Text(p.libelle)),
                ],
                selected: {_periode},
                onSelectionChanged: (s) => setState(() => _periode = s.first),
              ),
            ),
            const SizedBox(height: 16),
            ...bilanAsync.when(
              loading: () => const [LinearProgressIndicator()],
              error: (e, _) => [Text('Erreur : $e')],
              data: (bilan) => [
                // Cartes KPI principales
                Row(
                  children: [
                    Expanded(
                      child: _CarteKpi(
                        libelle: 'Chiffre d\'affaires',
                        valeur: formatFcfa(bilan.chiffreAffaires),
                        icone: AppIcons.payments,
                        couleur: cs.primary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _CarteKpi(
                        libelle: 'Encaissé',
                        valeur: formatFcfa(bilan.encaisse),
                        icone: AppIcons.ready,
                        couleur: context.palette.success,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _CarteKpi(
                  libelle: 'Reste à encaisser (${bilan.impayes.length} commande(s))',
                  valeur: formatFcfa(bilan.resteAEncaisser),
                  icone: AppIcons.wallet,
                  couleur: bilan.resteAEncaisser > 0 ? cs.error : cs.primary,
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _Compteur('Commandes', '${bilan.nbCommandes}'),
                        _Compteur('Livrées', '${bilan.nbLivrees}'),
                        _Compteur(
                          'En retard',
                          '${bilan.nbEnRetard}',
                          couleur: bilan.nbEnRetard > 0 ? cs.error : null,
                        ),
                      ],
                    ),
                  ),
                ),

                // Évolution sur 6 mois
                const SizedBox(height: 20),
                Text('Évolution sur 6 mois', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: _GraphiqueMensuel(mois: bilan.evolutionMensuelle),
                  ),
                ),

                // Modèles les plus demandés
                if (bilan.topModeles.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text('Modèles les plus demandés', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Card(
                    child: Column(
                      children: [
                        for (final (nom, nb) in bilan.topModeles)
                          ListTile(
                            dense: true,
                            leading: const Icon(AppIcons.navModels),
                            title: Text(nom),
                            trailing: Text(
                              '$nb pièce${nb > 1 ? 's' : ''}',
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],

                // Liste des impayés / restes à encaisser
                const SizedBox(height: 20),
                Text(
                  'Impayés / Restes à encaisser (${bilan.impayes.length})',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: bilan.impayes.isNotEmpty ? cs.error : null,
                  ),
                ),
                const SizedBox(height: 8),
                if (bilan.impayes.isEmpty)
                  const Text('Toutes les commandes de cette période sont soldées.')
                else
                  Card(
                    child: Column(
                      children: [
                        for (final c in bilan.impayes)
                          ListTile(
                            title: Text(c.clientNom),
                            subtitle: Text(
                              'Commande n° ${c.id} · ${c.statut.libelle} · '
                              'Versé ${formatFcfa(c.avance)} / ${formatFcfa(c.prixTotal)}',
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  formatFcfa(c.reste),
                                  style: theme.textTheme.titleSmall?.copyWith(color: cs.error),
                                ),
                                if (c.clientTelephone.isNotEmpty)
                                  IconButton(
                                    tooltip: 'Relancer sur WhatsApp',
                                    icon: const Icon(AppIcons.whatsapp),
                                    onPressed: () => _relancerWhatsapp(context, c),
                                  ),
                              ],
                            ),
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => CommandeDetailScreen(commandeId: c.id!),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 24),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CarteKpi extends StatelessWidget {
  const _CarteKpi({
    required this.libelle,
    required this.valeur,
    required this.icone,
    required this.couleur,
  });

  final String libelle;
  final String valeur;
  final IconData icone;
  final Color couleur;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icone, size: 18, color: couleur),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    libelle,
                    style: theme.textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              valeur,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: couleur,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Compteur extends StatelessWidget {
  const _Compteur(this.libelle, this.valeur, {this.couleur});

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
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.bold,
            color: couleur,
          ),
        ),
        Text(libelle, style: theme.textTheme.bodySmall),
      ],
    );
  }
}

/// Graphique en barres léger (total vs encaissé) sur 6 mois.
class _GraphiqueMensuel extends StatelessWidget {
  const _GraphiqueMensuel({required this.mois});

  final List<MoisChiffre> mois;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final maxVal = mois.fold<int>(0, (acc, m) => m.total > acc ? m.total : acc);
    if (maxVal == 0) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: Text('Pas encore de données sur les 6 derniers mois.')),
      );
    }
    const hauteurMax = 110.0;
    final fmtMois = DateFormat('MMM', 'fr');
    return Column(
      children: [
        SizedBox(
          height: hauteurMax + 36,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final m in mois)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (m.total > 0)
                          Text(
                            _abreger(m.total),
                            style: theme.textTheme.labelSmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        const SizedBox(height: 4),
                        SizedBox(
                          height: hauteurMax,
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: Stack(
                              alignment: Alignment.bottomCenter,
                              children: [
                                Container(
                                  width: 22,
                                  height: (m.total / maxVal) * hauteurMax,
                                  decoration: BoxDecoration(
                                    color: cs.primaryContainer,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                                Container(
                                  width: 22,
                                  height: (m.encaisse.clamp(0, m.total) / maxVal) * hauteurMax,
                                  decoration: BoxDecoration(
                                    color: cs.primary,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(fmtMois.format(m.mois), style: theme.textTheme.labelSmall),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _Legende(couleur: cs.primary, texte: 'Encaissé'),
            const SizedBox(width: 16),
            _Legende(couleur: cs.primaryContainer, texte: 'Chiffre d\'affaires'),
          ],
        ),
      ],
    );
  }

  static String _abreger(int montant) {
    if (montant >= 1000000) return '${(montant / 1000000).toStringAsFixed(1)}M';
    if (montant >= 1000) return '${(montant / 1000).round()}k';
    return '$montant';
  }
}

class _Legende extends StatelessWidget {
  const _Legende({required this.couleur, required this.texte});

  final Color couleur;
  final String texte;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: couleur, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(width: 4),
          Text(texte, style: Theme.of(context).textTheme.labelSmall),
        ],
      );
}
