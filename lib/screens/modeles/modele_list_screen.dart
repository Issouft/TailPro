import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/icons/app_icons.dart';
import '../../models/modele.dart';
import '../../providers.dart';
import '../../services/photos.dart';
import 'modele_form_screen.dart';

/// Catalogue des modèles de l'atelier, en grille de photos.
class ModeleListScreen extends ConsumerStatefulWidget {
  const ModeleListScreen({super.key});

  @override
  ConsumerState<ModeleListScreen> createState() => _ModeleListScreenState();
}

class _ModeleListScreenState extends ConsumerState<ModeleListScreen> {
  bool _archives = false;
  String? _categorie;

  void _ouvrir([Modele? m]) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ModeleFormScreen(modele: m)),
      );

  @override
  Widget build(BuildContext context) {
    final modeles = ref.watch(modelesProvider(_archives));
    return Scaffold(
      appBar: AppBar(
        title: Text(_archives ? 'Modèles archivés' : 'Modèles'),
        actions: [
          IconButton(
            tooltip: _archives ? 'Modèles actifs' : 'Modèles archivés',
            icon: Icon(_archives ? AppIcons.unarchive : AppIcons.archive),
            onPressed: () => setState(() => _archives = !_archives),
          ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                for (final c in [null, ...categoriesModele])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(c ?? 'Tous'),
                      selected: _categorie == c,
                      onSelected: (_) => setState(() => _categorie = c),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: modeles.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Erreur : $e')),
              data: (tous) {
                final liste =
                    tous.where((m) => _categorie == null || m.categorie == _categorie).toList();
                if (liste.isEmpty) {
                  return Center(
                    child: Text(
                      _archives
                          ? 'Aucun modèle archivé.'
                          : 'Aucun modèle.\nAppuyez sur + pour créer votre catalogue.',
                      textAlign: TextAlign.center,
                    ),
                  );
                }
                return GridView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 220,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.72,
                  ),
                  itemCount: liste.length,
                  itemBuilder: (_, i) => _CarteModele(modele: liste[i], onTap: () => _ouvrir(liste[i])),
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: _archives
          ? null
          : FloatingActionButton(
              heroTag: 'fab_modeles',
              onPressed: _ouvrir,
              tooltip: 'Nouveau modèle',
              child: const Icon(AppIcons.addSimple),
            ),
    );
  }
}

class _CarteModele extends ConsumerWidget {
  const _CarteModele({required this.modele, required this.onTap});

  final Modele modele;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: PhotoLocale(modele.photoPrincipale, icone: AppIcons.navModels)),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(modele.nom,
                      style: theme.textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(
                    [
                      modele.categorie,
                      if (modele.delaiJours != null) '${modele.delaiJours} j',
                    ].join(' · '),
                    style: theme.textTheme.bodySmall,
                  ),
                  if (modele.prixIndicatif != null && ref.watch(peutVoirFinancesProvider))
                    Text(formatFcfa(modele.prixIndicatif!), style: theme.textTheme.labelLarge),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
