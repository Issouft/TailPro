import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../models/invitation_atelier.dart';
import '../../models/membre_atelier.dart';
import '../../models/permissions.dart';
import '../../providers.dart';
import '../../services/atelier_service.dart';
import 'inviter_membre_screen.dart';

/// Gestion de l'équipe de l'atelier : membres liés, permissions granulaires et invitations QR.
class EquipeScreen extends ConsumerWidget {
  const EquipeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final etatLocal = ref.watch(etatSynchroLocalProvider);
    final peutGerer = ref.watch(peutGererEquipeProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Équipe et appareils')),
      body: etatLocal.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Erreur : $e')),
        data: (etat) {
          if (!etat.estRattache || etat.atelierId == null) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Connectez-vous à un compte cloud pour partager l\'atelier '
                  'avec vos employés via QR code.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return _ContenuEquipe(
            atelierId: etat.atelierId!,
            atelierNom: etat.atelierNom.isEmpty ? 'Mon atelier' : etat.atelierNom,
            monUid: etat.userUid ?? '',
            peutGerer: peutGerer,
          );
        },
      ),
    );
  }
}

class _ContenuEquipe extends ConsumerWidget {
  const _ContenuEquipe({
    required this.atelierId,
    required this.atelierNom,
    required this.monUid,
    required this.peutGerer,
  });

  final String atelierId;
  final String atelierNom;
  final String monUid;
  final bool peutGerer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final membresAsync = ref.watch(membresAtelierProvider(atelierId));
    final invitationsAsync = ref.watch(invitationsAtelierProvider(atelierId));

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (peutGerer)
          FilledButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => InviterMembreScreen(
                  atelierId: atelierId,
                  atelierNom: atelierNom,
                  monUid: monUid,
                ),
              ),
            ),
            icon: const Icon(Icons.qr_code_2),
            label: const Text('Inviter un compte par QR code'),
          ),
        const SizedBox(height: 20),

        Text('Membres de l\'atelier', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        membresAsync.when(
          loading: () => const LinearProgressIndicator(),
          error: (e, _) => Text('Erreur : $e'),
          data: (membres) {
            final actifs = membres.where((m) => m.actif).toList();
            if (actifs.isEmpty) {
              return const Text('Aucun membre actif.');
            }
            return Card(
              child: Column(
                children: [
                  for (var i = 0; i < actifs.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    _TuileMembre(
                      membre: actifs[i],
                      estMoi: actifs[i].uid == monUid,
                      peutGerer: peutGerer,
                    ),
                  ],
                ],
              ),
            );
          },
        ),

        if (peutGerer) ...[
          const SizedBox(height: 24),
          Text('Invitations QR actives', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          invitationsAsync.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => Text('Erreur : $e'),
            data: (invitations) {
              final actives = invitations.where((i) => i.estValide()).toList();
              if (actives.isEmpty) {
                return Text(
                  'Aucune invitation en attente.',
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                );
              }
              return Card(
                child: Column(
                  children: [
                    for (var i = 0; i < actives.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      _TuileInvitation(invitation: actives[i]),
                    ],
                  ],
                ),
              );
            },
          ),
        ],
        const SizedBox(height: 32),
      ],
    );
  }
}

class _TuileMembre extends ConsumerWidget {
  const _TuileMembre({
    required this.membre,
    required this.estMoi,
    required this.peutGerer,
  });

  final MembreAtelier membre;
  final bool estMoi;
  final bool peutGerer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final modifiable = peutGerer && !membre.estProprietaire && !estMoi;
    final droits = membre.permissions.libellesActifs;
    final resume = membre.estProprietaire
        ? 'Chef d\'atelier · Accès complet'
        : '${membre.libelleRole}${droits.isEmpty ? ' · Accès standard' : ' · ${droits.join(', ')}'}';

    return ListTile(
      leading: CircleAvatar(
        backgroundColor: membre.estProprietaire ? scheme.primaryContainer : scheme.secondaryContainer,
        foregroundColor:
            membre.estProprietaire ? scheme.onPrimaryContainer : scheme.onSecondaryContainer,
        child: Icon(
          membre.estProprietaire ? Icons.admin_panel_settings_outlined : Icons.person_outline,
        ),
      ),
      title: Text(estMoi ? '${membre.nom} (vous)' : membre.nom),
      subtitle: Text('${membre.email}\n$resume'),
      isThreeLine: true,
      trailing: modifiable
          ? PopupMenuButton<String>(
              tooltip: 'Actions',
              onSelected: (action) async {
                if (action == 'permissions') {
                  await _editerPermissions(context, ref, membre);
                } else if (action == 'revoquer') {
                  await _revoquer(context, ref, membre);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'permissions', child: Text('Modifier les permissions')),
                PopupMenuItem(value: 'revoquer', child: Text('Révoquer l\'accès')),
              ],
            )
          : null,
    );
  }

  Future<void> _editerPermissions(
    BuildContext context,
    WidgetRef ref,
    MembreAtelier m,
  ) async {
    final res = await showModalBottomSheet<({RolePreset role, PermissionsAtelier perms})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FeuillePermissions(membre: m),
    );
    if (res == null || !context.mounted) return;
    try {
      await ref.read(atelierServiceProvider).modifierPermissions(
            atelierId: m.atelierId,
            memberUid: m.uid,
            rolePreset: res.role,
            permissions: res.perms,
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Permissions de ${m.nom} mises à jour.')),
        );
      }
    } on AtelierException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _revoquer(BuildContext context, WidgetRef ref, MembreAtelier m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Révoquer ${m.nom} ?'),
        content: const Text(
          'Cet appareil perdra immédiatement l\'accès aux données de l\'atelier.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Révoquer')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await ref.read(atelierServiceProvider).revoquerMembre(
          atelierId: m.atelierId,
          memberUid: m.uid,
        );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Accès de ${m.nom} révoqué.')),
      );
    }
  }
}

class _TuileInvitation extends ConsumerWidget {
  const _TuileInvitation({required this.invitation});

  final InvitationAtelier invitation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      leading: const Icon(Icons.qr_code_2),
      title: Text('${invitation.rolePreset.libelle} · ${invitation.utilisations}/${invitation.maxUtilisations}'),
      subtitle: Text(
        'Expire le ${formatDateCourte(invitation.expireLe)} à ${formatHeure(invitation.expireLe)}',
      ),
      trailing: IconButton(
        tooltip: 'Révoquer',
        icon: const Icon(Icons.delete_outline),
        onPressed: () => ref.read(atelierServiceProvider).revoquerInvitation(
              atelierId: invitation.atelierId,
              inviteId: invitation.id,
            ),
      ),
    );
  }
}

class _FeuillePermissions extends StatefulWidget {
  const _FeuillePermissions({required this.membre});

  final MembreAtelier membre;

  @override
  State<_FeuillePermissions> createState() => _FeuillePermissionsState();
}

class _FeuillePermissionsState extends State<_FeuillePermissions> {
  late RolePreset _role = widget.membre.rolePreset;
  late PermissionsAtelier _perms = widget.membre.permissions;

  void _maj(PermissionsAtelier p) {
    setState(() {
      _perms = p;
      _role = p.detecterRolePreset();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Permissions de ${widget.membre.nom}', style: theme.textTheme.titleMedium),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final r in [
                    RolePreset.tailleur,
                    RolePreset.receptionniste,
                    RolePreset.gerant,
                    RolePreset.personnalise,
                  ])
                    ChoiceChip(
                      label: Text(r.libelle),
                      selected: _role == r,
                      onSelected: (_) => setState(() {
                        _role = r;
                        if (r != RolePreset.personnalise) _perms = r.permissionsParDefaut;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Voir les prix et finances'),
                value: _perms.voirFinances,
                onChanged: (v) => _maj(_perms.copyWith(
                  voirFinances: v,
                  encaisser: v ? _perms.encaisser : false,
                )),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Enregistrer des paiements'),
                value: _perms.encaisser,
                onChanged: (v) => _maj(_perms.copyWith(
                  encaisser: v,
                  voirFinances: v ? true : _perms.voirFinances,
                )),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Supprimer des fiches'),
                value: _perms.supprimer,
                onChanged: (v) => _maj(_perms.copyWith(supprimer: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Gérer le catalogue de modèles'),
                value: _perms.gererCatalogue,
                onChanged: (v) => _maj(_perms.copyWith(gererCatalogue: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Paramètres et sauvegarde'),
                value: _perms.gererParametres,
                onChanged: (v) => _maj(_perms.copyWith(gererParametres: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Gérer l\'équipe'),
                value: _perms.gererEquipe,
                onChanged: (v) => _maj(_perms.copyWith(gererEquipe: v)),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => Navigator.pop(context, (role: _role, perms: _perms)),
                child: const Text('Enregistrer les permissions'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
