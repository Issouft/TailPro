import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/icons/app_icons.dart';
import '../../providers.dart';
import '../../services/atelier_service.dart';
import '../../services/auth_service.dart';
import '../equipe/scanner_invitation_screen.dart';

/// Écran affiché après connexion si le compte n'est rattaché à aucun atelier.
/// Permet au chef d'atelier de créer son atelier (en conservant ses données locales)
/// ou à un employé de rejoindre un atelier existant par QR code.
class OnboardingAtelierScreen extends ConsumerStatefulWidget {
  const OnboardingAtelierScreen({
    super.key,
    required this.compte,
    this.motifDeconnexion,
  });

  final CompteCloud compte;
  final String? motifDeconnexion;

  @override
  ConsumerState<OnboardingAtelierScreen> createState() => _OnboardingAtelierScreenState();
}

class _OnboardingAtelierScreenState extends ConsumerState<OnboardingAtelierScreen> {
  final _nomAtelier = TextEditingController();
  final _telephone = TextEditingController();
  bool _creationEnCours = false;
  bool _prefillFait = false;
  String? _erreur;

  @override
  void dispose() {
    _nomAtelier.dispose();
    _telephone.dispose();
    super.dispose();
  }

  Future<void> _creerAtelier() async {
    final nom = _nomAtelier.text.trim();
    if (nom.isEmpty) {
      setState(() => _erreur = 'Indiquez le nom de votre atelier.');
      return;
    }
    setState(() {
      _creationEnCours = true;
      _erreur = null;
    });
    try {
      final resultat = await ref.read(atelierServiceProvider).creerAtelier(
            compte: widget.compte,
            nomAtelier: nom,
            telephone: _telephone.text.trim(),
          );
      // Conserve les données SQLite existantes et enregistre le rattachement local.
      await ref.read(etatSynchroRepositoryProvider).enregistrerMembre(
            resultat.membre,
            atelierNom: resultat.atelier.nom,
          );
      final paramsRepo = ref.read(parametresRepositoryProvider);
      final params = await paramsRepo.lire();
      await paramsRepo.enregistrer(
        params.copyWith(
          nomAtelier: resultat.atelier.nom,
          telephone: resultat.atelier.telephone.isNotEmpty
              ? resultat.atelier.telephone
              : params.telephone,
        ),
      );
      ref.invalidate(parametresProvider);
      ref.invalidate(etatSynchroLocalProvider);
      // Pousse immédiatement les données locales existantes vers le cloud.
      unawaitedSync(ref);
    } on AtelierException catch (e) {
      if (mounted) setState(() => _erreur = e.message);
    } catch (e) {
      if (mounted) setState(() => _erreur = 'Impossible de créer l\'atelier : $e');
    } finally {
      if (mounted) setState(() => _creationEnCours = false);
    }
  }

  Future<void> _rejoindreParQr() async {
    final rejoint = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ScannerInvitationScreen(compte: widget.compte),
      ),
    );
    if (rejoint == true && mounted) {
      ref.invalidate(etatSynchroLocalProvider);
      ref.invalidate(parametresProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final params = ref.watch(parametresProvider).value;
    if (!_prefillFait && params != null) {
      _prefillFait = true;
      if (_nomAtelier.text.isEmpty && params.nomAtelier.isNotEmpty) {
        _nomAtelier.text = params.nomAtelier;
      }
      if (_telephone.text.isEmpty && params.telephone.isNotEmpty) {
        _telephone.text = params.telephone;
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Configurer mon atelier'),
        actions: [
          IconButton(
            tooltip: 'Se déconnecter',
            icon: const Icon(Icons.logout_outlined),
            onPressed: () async {
              await ref.read(authServiceProvider).deconnecter();
              ref.invalidate(etatSynchroLocalProvider);
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (widget.motifDeconnexion != null) ...[
            Card(
              color: scheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: scheme.onErrorContainer),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        widget.motifDeconnexion!,
                        style: TextStyle(color: scheme.onErrorContainer),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Text(
            'Bonjour ${widget.compte.nomAffiche}',
            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            widget.compte.email,
            style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 20),

          // Option 1 : Rejoindre un atelier existant par QR code (Employé)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.qr_code_scanner, size: 28, color: scheme.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Rejoindre un atelier',
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Scannez le QR code affiché sur le téléphone du chef d\'atelier '
                    'pour lier cet appareil avec les permissions attribuées.',
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _creationEnCours ? null : _rejoindreParQr,
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('Scanner le QR code d\'invitation'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Option 2 : Créer son propre atelier (Chef d'atelier)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(AppIcons.store, size: 28, color: scheme.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Créer mon atelier',
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Vous serez le chef d\'atelier avec tous les droits. '
                    'Vos clients, mesures et commandes déjà enregistrés sur ce téléphone '
                    'seront conservés et synchronisés.',
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _nomAtelier,
                    decoration: const InputDecoration(
                      labelText: 'Nom de l\'atelier *',
                      prefixIcon: Icon(Icons.storefront_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _telephone,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Téléphone de l\'atelier',
                      prefixIcon: Icon(Icons.phone_outlined),
                    ),
                  ),
                  if (_erreur != null) ...[
                    const SizedBox(height: 12),
                    Text(_erreur!, style: TextStyle(color: scheme.error)),
                  ],
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: _creationEnCours ? null : _creerAtelier,
                    icon: _creationEnCours
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.add_business_outlined),
                    label: const Text('Créer mon atelier'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

void unawaitedSync(WidgetRef ref) {
  ref.read(syncControllerProvider.notifier).synchroniser();
}
