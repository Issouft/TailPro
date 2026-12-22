import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/client.dart';
import '../../models/mesure.dart';
import '../../providers.dart';

/// Lit une saisie numérique ("82", "82,5" ou "82.5"). Null si vide ou invalide.
double? lireValeur(String texte) {
  final t = texte.trim().replaceAll(',', '.');
  return t.isEmpty ? null : double.tryParse(t);
}

/// Saisie d'une nouvelle prise de mesures à partir d'un gabarit (F-M1, F-M5).
/// Renvoie l'id de la prise enregistrée.
class SaisieMesuresScreen extends ConsumerStatefulWidget {
  const SaisieMesuresScreen({super.key, required this.client, this.precedente});

  final Client client;

  /// Dernière prise du client, pour reprendre ses valeurs.
  final PriseMesure? precedente;

  @override
  ConsumerState<SaisieMesuresScreen> createState() => _SaisieMesuresScreenState();
}

class _SaisieMesuresScreenState extends ConsumerState<SaisieMesuresScreen> {
  late String _gabarit = widget.precedente?.gabarit ?? widget.client.gabaritParDefaut;
  late String _typeVetement = widget.precedente?.typeVetement ?? 'ensemble';
  bool _toutAfficher = false;
  final _controleurs = <int, TextEditingController>{};
  final _remarque = TextEditingController();
  bool _enCours = false;

  @override
  void dispose() {
    for (final c in _controleurs.values) {
      c.dispose();
    }
    _remarque.dispose();
    super.dispose();
  }

  TextEditingController _ctrl(int champId) =>
      _controleurs.putIfAbsent(champId, TextEditingController.new);

  /// Recopie les valeurs de la dernière prise (même libellé de champ).
  void _reprendre(List<ChampMesure> champs) {
    final parLibelle = {
      for (final v in widget.precedente!.valeurs) v.libelle: v.valeur,
    };
    setState(() {
      for (final c in champs) {
        final v = parLibelle[c.libelle];
        if (v != null) _ctrl(c.id!).text = formatValeur(v);
      }
    });
  }

  Future<void> _enregistrer(List<ChampMesure> champs) async {
    final valeurs = <ValeurMesure>[];
    final horsPlage = <String>[];
    for (final c in champs) {
      final texte = _ctrl(c.id!).text;
      if (texte.trim().isEmpty) continue;
      final v = lireValeur(texte);
      if (v == null || v <= 0) {
        _message('« ${c.libelle} » doit être un nombre positif.');
        return;
      }
      if (c.horsPlage(v)) horsPlage.add('${c.libelle} : ${formatValeur(v)} ${c.unite}');
      valeurs.add(ValeurMesure(champId: c.id!, valeur: v));
    }
    if (valeurs.isEmpty) {
      _message('Saisissez au moins une mesure.');
      return;
    }
    // Règle 4.3 : valeur inhabituelle → alerte, le couturier confirme.
    if (horsPlage.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.warning_amber),
          title: const Text('Valeurs inhabituelles'),
          content: Text('${horsPlage.join('\n')}\n\nVérifiez la saisie. Enregistrer quand même ?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Corriger')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Enregistrer')),
          ],
        ),
      );
      if (ok != true) return;
    }

    setState(() => _enCours = true);
    final id = await ref.read(mesureRepositoryProvider).enregistrerPrise(PriseMesure(
          clientId: widget.client.id!,
          gabarit: _gabarit,
          typeVetement: _typeVetement,
          date: DateTime.now(),
          remarque: _remarque.text.trim(),
          valeurs: valeurs,
        ));
    if (!mounted) return;
    rafraichirClients(ref, widget.client.id);
    Navigator.pop(context, id);
  }

  void _message(String texte) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texte)));

  @override
  Widget build(BuildContext context) {
    final champs = ref.watch(champsMesureProvider(_gabarit));
    return Scaffold(
      appBar: AppBar(title: Text('Mesures · ${widget.client.nomComplet}')),
      body: champs.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Erreur : $e')),
        data: (liste) {
          final visibles =
              _toutAfficher ? liste : filtrerChampsParVetement(liste, _typeVetement);
          final filtreActif = visibles.length < liste.length;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SegmentedButton<String>(
                segments: [
                  for (final g in gabarits)
                    ButtonSegment(value: g, label: Text(libellesGabarit[g]!)),
                ],
                selected: {_gabarit},
                onSelectionChanged: (s) => setState(() => _gabarit = s.first),
              ),
              const SizedBox(height: 12),
              Text('Type d\'élément', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final t in typesVetement)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(libellesTypeVetement[t]!),
                          selected: _typeVetement == t,
                          onSelected: (_) => setState(() {
                            _typeVetement = t;
                            _toutAfficher = false;
                          }),
                        ),
                      ),
                  ],
                ),
              ),
              if (filtreActif || _toutAfficher)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _toutAfficher = !_toutAfficher),
                    icon: Icon(_toutAfficher ? Icons.filter_list : Icons.unfold_more, size: 18),
                    label: Text(
                      _toutAfficher
                          ? 'Afficher uniquement : ${libellesTypeVetement[_typeVetement]}'
                          : 'Afficher tous les champs (${liste.length})',
                    ),
                  ),
                ),
              if (widget.precedente != null) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => _reprendre(visibles),
                  icon: const Icon(Icons.history),
                  label: const Text('Reprendre les dernières mesures'),
                ),
              ],
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, box) {
                  final colonnes = box.maxWidth > 600 ? 3 : 2;
                  final largeur = (box.maxWidth - 12 * (colonnes - 1)) / colonnes;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final c in visibles)
                        SizedBox(
                          width: largeur,
                          child: _ChampSaisie(champ: c, controleur: _ctrl(c.id!)),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _remarque,
                decoration: const InputDecoration(labelText: 'Remarque (ex. préfère ample)'),
                maxLines: 2,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _enCours ? null : () => _enregistrer(visibles),
                icon: const Icon(Icons.check),
                label: const Text('Enregistrer les mesures'),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Un champ de mesure ; signale en direct une valeur hors plage habituelle.
class _ChampSaisie extends StatefulWidget {
  const _ChampSaisie({required this.champ, required this.controleur});

  final ChampMesure champ;
  final TextEditingController controleur;

  @override
  State<_ChampSaisie> createState() => _ChampSaisieState();
}

class _ChampSaisieState extends State<_ChampSaisie> {
  @override
  Widget build(BuildContext context) {
    final v = lireValeur(widget.controleur.text);
    final alerte = v != null && (v <= 0 || widget.champ.horsPlage(v));
    return TextField(
      controller: widget.controleur,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
      textInputAction: TextInputAction.next,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: widget.champ.libelle,
        suffixText: widget.champ.unite,
        helperText: alerte ? 'Valeur inhabituelle' : null,
        helperStyle: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    );
  }
}
