import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/format.dart';
import '../../models/invitation_atelier.dart';
import '../../models/permissions.dart';
import '../../providers.dart';
import '../../services/atelier_service.dart';

/// Écran de création d'une invitation QR par le chef d'atelier (ou gestionnaire d'équipe).
class InviterMembreScreen extends ConsumerStatefulWidget {
  const InviterMembreScreen({
    super.key,
    required this.atelierId,
    required this.atelierNom,
    required this.monUid,
  });

  final String atelierId;
  final String atelierNom;
  final String monUid;

  @override
  ConsumerState<InviterMembreScreen> createState() => _InviterMembreScreenState();
}

class _InviterMembreScreenState extends ConsumerState<InviterMembreScreen> {
  RolePreset _role = RolePreset.tailleur;
  PermissionsAtelier _permissions = RolePreset.tailleur.permissionsParDefaut;
  int _validiteMinutes = 15;
  int _maxUtilisations = 1;
  bool _enCours = false;
  InvitationCreee? _invitation;

  static const _validites = {
    15: '15 minutes (recommandé)',
    60: '1 heure',
    24 * 60: '24 heures',
  };

  void _choisirRole(RolePreset preset) {
    setState(() {
      _role = preset;
      if (preset != RolePreset.personnalise) {
        _permissions = preset.permissionsParDefaut;
      }
    });
  }

  void _majPerm(PermissionsAtelier nouvelles) {
    setState(() {
      _permissions = nouvelles;
      _role = nouvelles.detecterRolePreset();
    });
  }

  Future<void> _generer() async {
    setState(() => _enCours = true);
    try {
      final creee = await ref.read(atelierServiceProvider).creerInvitation(
            atelierId: widget.atelierId,
            atelierNom: widget.atelierNom,
            creeParUid: widget.monUid,
            rolePreset: _role,
            permissions: _permissions,
            validite: Duration(minutes: _validiteMinutes),
            maxUtilisations: _maxUtilisations,
          );
      if (mounted) setState(() => _invitation = creee);
    } on AtelierException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  Future<void> _revoquer() async {
    final inv = _invitation;
    if (inv == null) return;
    await ref.read(atelierServiceProvider).revoquerInvitation(
          atelierId: widget.atelierId,
          inviteId: inv.invitation.id,
        );
    if (!mounted) return;
    setState(() => _invitation = null);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Invitation révoquée.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Inviter par QR code')),
      body: _invitation == null ? _formulaire(context) : _apercuQr(context, _invitation!),
    );
  }

  Widget _formulaire(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rolesProposes = [
      RolePreset.tailleur,
      RolePreset.receptionniste,
      RolePreset.gerant,
      RolePreset.personnalise,
    ];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('1. Choisir un profil de permissions', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final r in rolesProposes)
              ChoiceChip(
                label: Text(r.libelle),
                selected: _role == r,
                onSelected: (_) => _choisirRole(r),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          _role.description,
          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 20),

        Text('2. Ajuster les permissions détaillées', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              SwitchListTile(
                title: const Text('Voir les prix et finances'),
                subtitle: const Text('Tarifs, montants commandes, reste à payer et bilan'),
                value: _permissions.voirFinances,
                onChanged: (v) => _majPerm(_permissions.copyWith(
                  voirFinances: v,
                  encaisser: v ? _permissions.encaisser : false,
                )),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Enregistrer des paiements'),
                subtitle: const Text('Saisir les avances et encaisser les soldes'),
                value: _permissions.encaisser,
                onChanged: (v) => _majPerm(_permissions.copyWith(
                  encaisser: v,
                  voirFinances: v ? true : _permissions.voirFinances,
                )),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Supprimer des fiches'),
                subtitle: const Text('Clients, commandes, modèles et rendez-vous'),
                value: _permissions.supprimer,
                onChanged: (v) => _majPerm(_permissions.copyWith(supprimer: v)),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Gérer le catalogue de modèles'),
                subtitle: const Text('Ajouter, modifier ou archiver des modèles'),
                value: _permissions.gererCatalogue,
                onChanged: (v) => _majPerm(_permissions.copyWith(gererCatalogue: v)),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Paramètres et sauvegarde'),
                subtitle: const Text('Réglages de l\'atelier, champs de mesure et sauvegardes'),
                value: _permissions.gererParametres,
                onChanged: (v) => _majPerm(_permissions.copyWith(gererParametres: v)),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Gérer l\'équipe'),
                subtitle: const Text('Inviter des comptes et modifier leurs accès'),
                value: _permissions.gererEquipe,
                onChanged: (v) => _majPerm(_permissions.copyWith(gererEquipe: v)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        Text('3. Validité du QR code', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        DropdownButtonFormField<int>(
          key: ValueKey('validite-$_validiteMinutes-${_validites.length}'),
          initialValue: _validiteMinutes,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Durée d\'expiration'),
          items: [
            for (final e in _validites.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _validiteMinutes = v);
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          key: ValueKey('max-util-$_maxUtilisations-3'),
          initialValue: _maxUtilisations,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Nombre d\'appareils autorisés'),
          items: const [
            DropdownMenuItem(value: 1, child: Text('1 appareil (usage unique)')),
            DropdownMenuItem(value: 3, child: Text('Jusqu\'à 3 appareils')),
            DropdownMenuItem(value: 10, child: Text('Jusqu\'à 10 appareils')),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _maxUtilisations = v);
          },
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: _enCours ? null : _generer,
          icon: _enCours
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.qr_code_2),
          label: const Text('Générer le QR code d\'invitation'),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _apercuQr(BuildContext context, InvitationCreee creee) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final inv = creee.invitation;
    final droits = inv.permissions.libellesActifs;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Text(
                  inv.atelierNom,
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  'Rôle attribué : ${inv.rolePreset.libelle}',
                  style: theme.textTheme.titleSmall?.copyWith(color: scheme.primary),
                ),
                const SizedBox(height: 16),
                // Fond blanc fixe requis pour la lisibilité optique du QR code en mode sombre.
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: SizedBox(
                    width: 220,
                    height: 220,
                    child: PrettyQrView.data(
                      data: creee.qrData,
                      decoration: const PrettyQrDecoration(
                        shape: PrettyQrSmoothSymbol(color: Colors.black),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Valable jusqu\'au ${formatDateCourte(inv.expireLe)} à ${formatHeure(inv.expireLe)}',
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: droits.isEmpty
                      ? [const Chip(label: Text('Accès standard atelier'))]
                      : [for (final d in droits) Chip(label: Text(d))],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: creee.qrData));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Lien d\'invitation copié.')),
                    );
                  }
                },
                icon: const Icon(Icons.copy_outlined),
                label: const Text('Copier le lien'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: () => SharePlus.instance.share(
                  ShareParams(
                    text: 'Rejoignez l\'atelier ${inv.atelierNom} sur Tail Pro :\n${creee.qrData}',
                    subject: 'Invitation Tail Pro · ${inv.atelierNom}',
                  ),
                ),
                icon: const Icon(Icons.share_outlined),
                label: const Text('Partager'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextButton.icon(
          onPressed: _revoquer,
          icon: Icon(Icons.block, color: scheme.error),
          label: Text('Révoquer ce QR code', style: TextStyle(color: scheme.error)),
        ),
      ],
    );
  }
}
