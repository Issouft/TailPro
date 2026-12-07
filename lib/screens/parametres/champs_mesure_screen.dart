import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/mesure.dart';
import '../../providers.dart';
import '../saisie_texte_dialog.dart';

/// Gestion des champs de mesure de chaque gabarit (F-M3).
class ChampsMesureScreen extends ConsumerStatefulWidget {
  const ChampsMesureScreen({super.key});

  @override
  ConsumerState<ChampsMesureScreen> createState() => _ChampsMesureScreenState();
}

class _ChampsMesureScreenState extends ConsumerState<ChampsMesureScreen> {
  String _gabarit = 'femme';

  Future<String?> _demanderLibelle(String titre, [String initial = '']) =>
      saisirTexte(context, titre: titre, libelle: 'Nom de la mesure', initial: initial);

  @override
  Widget build(BuildContext context) {
    final champs = ref.watch(tousChampsMesureProvider(_gabarit));
    final repo = ref.read(mesureRepositoryProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Champs de mesure')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: SegmentedButton<String>(
              segments: [
                for (final g in gabarits) ButtonSegment(value: g, label: Text(libellesGabarit[g]!)),
              ],
              selected: {_gabarit},
              onSelectionChanged: (s) => setState(() => _gabarit = s.first),
            ),
          ),
          Expanded(
            child: champs.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Erreur : $e')),
              data: (liste) => ListView(
                padding: const EdgeInsets.only(bottom: 96),
                children: [
                  for (final c in liste)
                    SwitchListTile(
                      title: Text(c.libelle),
                      subtitle: Text(c.actif ? 'Affichée' : 'Masquée'),
                      value: c.actif,
                      secondary: IconButton(
                        tooltip: 'Renommer',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () async {
                          final l = await _demanderLibelle('Renommer', c.libelle);
                          if (l == null) return;
                          await repo.renommerChamp(c.id!, l);
                          rafraichirParametres(ref);
                        },
                      ),
                      onChanged: (v) async {
                        await repo.activerChamp(c.id!, v);
                        rafraichirParametres(ref);
                      },
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final l = await _demanderLibelle('Nouvelle mesure (${libellesGabarit[_gabarit]})');
          if (l == null) return;
          await repo.ajouterChamp(_gabarit, l);
          rafraichirParametres(ref);
        },
        icon: const Icon(Icons.add),
        label: const Text('Mesure'),
      ),
    );
  }
}
