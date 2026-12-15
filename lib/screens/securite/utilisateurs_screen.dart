import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/utilisateur.dart';
import '../../providers.dart';
import '../saisie_texte_dialog.dart';
import 'dialogues_pin.dart';

/// Paramètres › Utilisateurs et code PIN (réservé à l'administrateur).
class UtilisateursScreen extends ConsumerWidget {
  const UtilisateursScreen({super.key});

  static const _delais = {1: '1 minute', 5: '5 minutes', 15: '15 minutes', 30: '30 minutes'};

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final utilisateurs = ref.watch(utilisateursProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Utilisateurs et code PIN')),
      body: utilisateurs.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Erreur : $e')),
        data: (liste) => _contenu(context, ref, liste),
      ),
    );
  }

  Widget _contenu(BuildContext context, WidgetRef ref, List<Utilisateur> liste) {
    final theme = Theme.of(context);
    final moi = ref.watch(sessionProvider);
    final actif = verrouActif(liste);
    final minutes = ref.watch(parametresProvider).value?.verrouMinutes ?? 5;
    Widget titre(String t) => Padding(
          padding: const EdgeInsets.only(top: 24, bottom: 8),
          child: Text(t, style: theme.textTheme.titleMedium),
        );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!actif)
          Card(
            color: theme.colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.lock_open, size: 32),
                    title: Text('Pas de code PIN'),
                    subtitle: Text(
                      'Toute personne qui a ce téléphone peut tout voir et tout modifier. '
                      'Choisissez votre code PIN pour verrouiller l\'appli, puis créez '
                      'les comptes de vos employés.',
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: moi?.id == null ? null : () => _activer(context, ref, moi!),
                    icon: const Icon(Icons.pin_outlined),
                    label: const Text('Choisir mon code PIN'),
                  ),
                ],
              ),
            ),
          ),

        titre('Comptes'),
        Card(
          child: Column(
            children: [
              for (final u in liste)
                ListTile(
                  leading: Icon(u.estAdmin ? Icons.admin_panel_settings_outlined : Icons.person_outline),
                  title: Text(u.id == moi?.id ? '${u.nom} (vous)' : u.nom),
                  subtitle: Text([u.libelleRole, if (!u.aUnPin) 'pas de code PIN'].join(' · ')),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'Actions',
                    onSelected: (a) => _action(context, ref, liste, u, a),
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'renommer', child: Text('Renommer')),
                      if (actif || u.id != moi?.id)
                        const PopupMenuItem(value: 'pin', child: Text('Changer le code PIN')),
                      if (u.id != moi?.id) ...[
                        PopupMenuItem(
                          value: 'role',
                          child: Text(u.estAdmin ? 'Passer employé' : 'Passer administrateur'),
                        ),
                        const PopupMenuItem(value: 'supprimer', child: Text('Supprimer')),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (actif)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _ajouter(context, ref),
              icon: const Icon(Icons.person_add_alt),
              label: const Text('Ajouter un compte'),
            ),
          ),
        Text(
          'Un employé ne peut pas supprimer, ni ouvrir les paramètres et la sauvegarde, '
          'ni voir les prix et les paiements.',
          style: theme.textTheme.bodySmall,
        ),

        if (actif) ...[
          titre('Verrouillage'),
          DropdownButtonFormField<int>(
            key: ValueKey('verrou-$minutes'),
            initialValue: _delais.containsKey(minutes) ? minutes : 5,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Redemander le code après',
              helperText: 'Temps passé hors de l\'appli',
            ),
            items: [
              for (final e in _delais.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) async {
              if (v == null) return;
              await ref.read(parametresRepositoryProvider).enregistrerVerrou(v);
              ref.invalidate(parametresProvider);
            },
          ),
          FutureBuilder<bool>(
            future: ref.read(biometrieProvider).disponible(),
            builder: (context, snap) {
              if (snap.data != true) return const SizedBox.shrink();
              final bioActive = ref.watch(parametresProvider).value?.biometrieActive ?? true;
              return SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.fingerprint),
                title: const Text('Déverrouillage par biométrie'),
                subtitle: const Text('Empreinte digitale ou reconnaissance faciale'),
                value: bioActive,
                onChanged: (oui) async {
                  await ref.read(parametresRepositoryProvider).enregistrerBiometrie(oui);
                  ref.invalidate(parametresProvider);
                },
              );
            },
          ),
          if (moi != null && moi.estAdmin && moi.id != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _nouveauSecours(context, ref, moi),
                icon: const Icon(Icons.key),
                label: const Text('Nouveau code de secours'),
              ),
            ),
            if (liste.length == 1)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => _retirer(context, ref, moi),
                  icon: const Icon(Icons.lock_open),
                  label: const Text('Retirer le code PIN'),
                ),
              ),
          ],
        ],
        const SizedBox(height: 32),
      ],
    );
  }

  void _message(BuildContext context, String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  /// Premier code PIN de l'administrateur : le verrouillage s'active.
  Future<void> _activer(BuildContext context, WidgetRef ref, Utilisateur moi) async {
    final pin = await choisirPin(
      context,
      titre: 'Votre code PIN',
      pour: 'Il sera demandé à chaque ouverture de Tail Pro.',
    );
    if (pin == null || !context.mounted) return;
    final repo = ref.read(utilisateurRepositoryProvider);
    await repo.definirPin(moi.id!, pin);
    final secours = await repo.nouveauSecours(moi.id!);
    if (!context.mounted) return;
    await montrerCodeSecours(context, secours);
    await rafraichirUtilisateurs(ref);
    if (context.mounted) _message(context, 'Code PIN activé');
  }

  Future<void> _nouveauSecours(BuildContext context, WidgetRef ref, Utilisateur moi) async {
    final ok = await _confirmer(
      context,
      'Nouveau code de secours ?',
      'L\'ancien code de secours ne marchera plus.',
      'Créer',
    );
    if (!ok || !context.mounted) return;
    final code = await ref.read(utilisateurRepositoryProvider).nouveauSecours(moi.id!);
    if (!context.mounted) return;
    await montrerCodeSecours(context, code);
    await rafraichirUtilisateurs(ref);
  }

  Future<void> _retirer(BuildContext context, WidgetRef ref, Utilisateur moi) async {
    final ok = await _confirmer(
      context,
      'Retirer le code PIN ?',
      'L\'appli s\'ouvrira sans code : toute personne qui a ce téléphone pourra tout voir.',
      'Retirer',
    );
    if (!ok) return;
    await ref.read(utilisateurRepositoryProvider).definirPin(moi.id!, null);
    await rafraichirUtilisateurs(ref);
  }

  Future<void> _ajouter(BuildContext context, WidgetRef ref) async {
    final compte = await saisirNouveauCompte(context);
    if (compte == null) return;
    await ref.read(utilisateurRepositoryProvider).ajouter(
          nom: compte.nom,
          role: compte.role,
          pin: compte.pin,
        );
    await rafraichirUtilisateurs(ref);
    if (context.mounted) _message(context, 'Compte de ${compte.nom} créé');
  }

  Future<void> _action(
    BuildContext context,
    WidgetRef ref,
    List<Utilisateur> liste,
    Utilisateur u,
    String action,
  ) async {
    final repo = ref.read(utilisateurRepositoryProvider);
    final moi = ref.read(sessionProvider)?.id;
    switch (action) {
      case 'renommer':
        final nom = await saisirTexte(context, titre: 'Renommer', libelle: 'Nom', initial: u.nom);
        if (nom == null) return;
        await repo.renommer(u.id!, nom);
      case 'pin':
        final pin = await choisirPin(context, pour: 'Nouveau code PIN de ${u.nom}.');
        if (pin == null) return;
        await repo.definirPin(u.id!, pin);
        if (context.mounted) _message(context, 'Code PIN de ${u.nom} changé');
      case 'role':
        if (u.estAdmin) {
          final motif = motifGarderAdmin(liste, u, moi: moi);
          if (motif != null) {
            if (context.mounted) _message(context, motif);
            return;
          }
        }
        await repo.changerRole(u.id!, u.estAdmin ? Utilisateur.roleEmploye : Utilisateur.roleAdmin);
      case 'supprimer':
        final motif = motifGarderAdmin(liste, u, moi: moi);
        if (motif != null) {
          _message(context, motif);
          return;
        }
        final ok = await _confirmer(
          context,
          'Supprimer le compte de ${u.nom} ?',
          'Cette personne ne pourra plus ouvrir l\'appli. Les clients et commandes ne changent pas.',
          'Supprimer',
        );
        if (!ok) return;
        await repo.supprimer(u.id!);
    }
    await rafraichirUtilisateurs(ref);
  }

  Future<bool> _confirmer(BuildContext context, String titre, String texte, String bouton) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(titre),
          content: Text(texte),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(bouton)),
          ],
        ),
      ) ==
      true;
}
