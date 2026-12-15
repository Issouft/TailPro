import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../models/commande.dart';
import '../../models/modele.dart';
import '../../providers.dart';
import '../../services/photos.dart';

/// Création ou modification d'un modèle du catalogue.
///
/// Avec [depuisCommande], crée un modèle à partir des photos de cette commande
/// (copiées, pas partagées) puis le rattache à la commande.
class ModeleFormScreen extends ConsumerStatefulWidget {
  const ModeleFormScreen({super.key, this.modele, this.depuisCommande})
      : assert(modele == null || depuisCommande == null);

  final Modele? modele;
  final Commande? depuisCommande;

  @override
  ConsumerState<ModeleFormScreen> createState() => _ModeleFormScreenState();
}

class _ModeleFormScreenState extends ConsumerState<ModeleFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _nom = TextEditingController(text: widget.modele?.nom);
  late final _prix = TextEditingController(text: _prixInitial()?.toString());
  late final _delai = TextEditingController(text: widget.modele?.delaiJours?.toString());
  late String _categorie = widget.modele?.categorie ?? categoriesModele.first;
  late final List<String> _photos = [
    ...?widget.modele?.photos,
    ...?widget.depuisCommande?.photosModele,
  ];
  final _photosAjoutees = <String>[];
  bool _enCours = false;
  bool _enregistre = false;

  @override
  void dispose() {
    for (final c in [_nom, _prix, _delai]) {
      c.dispose();
    }
    // Photos prises mais jamais enregistrées : on ne les garde pas.
    if (!_enregistre) {
      for (final p in _photosAjoutees) {
        Photos.supprimer(p);
      }
    }
    super.dispose();
  }

  /// Prix d'une pièce : celui du modèle, ou celui de la commande d'origine.
  int? _prixInitial() {
    if (widget.modele != null) return widget.modele!.prixIndicatif;
    final c = widget.depuisCommande;
    if (c == null || c.prixTotal <= 0) return null;
    return c.prixTotal ~/ (c.quantite < 1 ? 1 : c.quantite);
  }

  /// Un modèle du même nom est déjà au catalogue : on propose de le rattacher
  /// à la commande plutôt que de créer un doublon. Renvoie vrai si c'est réglé.
  Future<bool> _doublon(Modele existant) async {
    final lier = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Modèle déjà au catalogue'),
        content: Text('Le catalogue contient déjà « ${existant.nom} »'
            '${existant.actif ? '' : ' (archivé)'}. '
            'Voulez-vous rattacher ce modèle à la commande ?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Changer le nom')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Rattacher')),
        ],
      ),
    );
    if (lier != true) return false;
    final modeles = ref.read(modeleRepositoryProvider);
    if (!existant.actif) await modeles.archiver(existant.id!, false);
    await ref.read(commandeRepositoryProvider).lierModele(widget.depuisCommande!.id!, existant.id!);
    return true;
  }

  Future<void> _enregistrer() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _enCours = true);
    final repo = ref.read(modeleRepositoryProvider);
    final commande = widget.depuisCommande;
    var photos = _photos;

    if (commande != null) {
      final existant = await repo.parNom(_nom.text);
      if (!mounted) return;
      if (existant != null) {
        if (!await _doublon(existant)) {
          if (mounted) setState(() => _enCours = false);
          return;
        }
        _terminer();
        return;
      }
      // Photos de la commande copiées : le modèle et la commande gardent chacun les leurs.
      photos = [];
      for (final p in _photos) {
        if (!commande.photosModele.contains(p)) {
          photos.add(p);
          continue;
        }
        final copie = await Photos.copier(p);
        if (copie != null) photos.add(copie);
      }
    }

    final m = Modele(
      id: widget.modele?.id,
      nom: _nom.text.trim(),
      categorie: _categorie,
      prixIndicatif: lireMontant(_prix.text),
      delaiJours: int.tryParse(_delai.text.trim()),
      photos: photos,
      actif: widget.modele?.actif ?? true,
      creeLe: widget.modele?.creeLe ?? DateTime.now(),
    );
    final id = await repo.enregistrer(m);
    if (commande != null) {
      await ref.read(commandeRepositoryProvider).lierModele(commande.id!, id);
    }
    // Photos retirées du modèle : fichiers supprimés.
    for (final p in [...?widget.modele?.photos, ..._photosAjoutees]) {
      if (!_photos.contains(p)) Photos.supprimer(p);
    }
    _enregistre = true;
    _terminer();
  }

  void _terminer() {
    if (!mounted) return;
    rafraichirModeles(ref);
    if (widget.depuisCommande != null) {
      rafraichirCommandes(ref);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Modèle ajouté au catalogue et rattaché à la commande')),
      );
    }
    Navigator.pop(context);
  }

  Future<void> _menu(String action) async {
    final repo = ref.read(modeleRepositoryProvider);
    final m = widget.modele!;
    switch (action) {
      case 'archiver':
        await repo.archiver(m.id!, m.actif);
      case 'supprimer':
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Supprimer ce modèle ?'),
            content: const Text('S\'il a déjà été commandé, il sera archivé à la place.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Supprimer')),
            ],
          ),
        );
        if (ok != true) return;
        final supprime = await repo.supprimer(m.id!);
        if (supprime) {
          for (final p in m.photos) {
            Photos.supprimer(p);
          }
        } else if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Modèle déjà commandé : il a été archivé.')),
          );
        }
    }
    if (!mounted) return;
    rafraichirModeles(ref);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final existant = widget.modele;
    final voirFinances = ref.watch(peutVoirFinancesProvider);
    final peutSupprimer = ref.watch(peutSupprimerProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(existant != null
            ? 'Modifier le modèle'
            : (widget.depuisCommande != null ? 'Ajouter au catalogue' : 'Nouveau modèle')),
        actions: [
          if (existant != null)
            PopupMenuButton<String>(
              onSelected: _menu,
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'archiver',
                  child: Text(existant.actif ? 'Archiver' : 'Désarchiver'),
                ),
                if (peutSupprimer) const PopupMenuItem(value: 'supprimer', child: Text('Supprimer')),
              ],
            ),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            GaleriePhotos(
              photos: _photos,
              taille: 140,
              onAjout: (p) => setState(() {
                _photos.add(p);
                _photosAjoutees.add(p);
              }),
              onRetrait: (p) => setState(() => _photos.remove(p)),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _nom,
              decoration: const InputDecoration(labelText: 'Nom du modèle *'),
              textCapitalization: TextCapitalization.sentences,
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Le nom est obligatoire' : null,
            ),
            const SizedBox(height: 16),
            SegmentedButton<String>(
              segments: [
                for (final c in categoriesModele) ButtonSegment(value: c, label: Text(c)),
              ],
              selected: {_categorie},
              onSelectionChanged: (s) => setState(() => _categorie = s.first),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                // Prix : administrateur seulement (l'employé garde le prix existant).
                if (voirFinances) ...[
                  Expanded(
                    child: TextFormField(
                      controller: _prix,
                      decoration: const InputDecoration(labelText: 'Prix indicatif', suffixText: 'FCFA'),
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: TextFormField(
                    controller: _delai,
                    decoration: const InputDecoration(
                      labelText: 'Délai de confection',
                      suffixText: 'jours',
                      helperText: 'Vide : délai par défaut',
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _enCours ? null : _enregistrer,
              icon: const Icon(Icons.check),
              label: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
  }
}
