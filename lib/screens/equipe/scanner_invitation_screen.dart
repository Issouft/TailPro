import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../models/invitation_atelier.dart';
import '../../providers.dart';
import '../../services/atelier_service.dart';
import '../../services/auth_service.dart';
import '../../services/qr_invitation.dart';

/// Écran de scan d'un QR code d'invitation pour rejoindre un atelier Tail Pro.
/// Propose aussi le collage manuel d'un lien d'invitation (utile à distance).
class ScannerInvitationScreen extends ConsumerStatefulWidget {
  const ScannerInvitationScreen({super.key, required this.compte});

  final CompteCloud compte;

  @override
  ConsumerState<ScannerInvitationScreen> createState() => _ScannerInvitationScreenState();
}

class _ScannerInvitationScreenState extends ConsumerState<ScannerInvitationScreen> {
  final _controleur = MobileScannerController();
  bool _traite = false;
  DateTime? _dernierAvertissement;

  @override
  void dispose() {
    _controleur.dispose();
    super.dispose();
  }

  Future<void> _surDetection(BarcodeCapture capture) async {
    if (_traite) return;
    final brut = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
    if (brut == null) return;
    await _traiterChaine(brut);
  }

  Future<void> _traiterChaine(String brut) async {
    final donnees = QrInvitation.decoder(brut);
    if (donnees == null) {
      _avertir('Ce QR code n\'est pas une invitation d\'atelier Tail Pro.');
      return;
    }
    setState(() => _traite = true);
    try {
      final inv = await ref.read(atelierServiceProvider).verifierInvitation(donnees);
      if (!mounted) return;
      final confirme = await _confirmerInvitation(inv);
      if (!confirme || !mounted) {
        setState(() => _traite = false);
        return;
      }

      // Vérifie si des données locales existent avant de les réinitialiser.
      final base = ref.read(databaseProvider);
      if (await base.aDesDonneesMetier() && mounted) {
        final ecrase = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Remplacer les données locales ?'),
            content: const Text(
              'Cet appareil contient déjà des données locales. En rejoignant '
              'cet atelier, elles seront remplacées par celles de l\'atelier.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Annuler'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Continuer'),
              ),
            ],
          ),
        );
        if (ecrase != true) {
          if (mounted) setState(() => _traite = false);
          return;
        }
      }

      final res = await ref.read(atelierServiceProvider).rejoindreAtelier(
            compte: widget.compte,
            donnees: donnees,
          );
      await base.viderDonneesAtelier();
      await ref.read(etatSynchroRepositoryProvider).enregistrerMembre(
            res.membre,
            atelierNom: res.atelier.nom,
          );
      final paramsRepo = ref.read(parametresRepositoryProvider);
      final params = await paramsRepo.lire();
      await paramsRepo.enregistrer(params.copyWith(nomAtelier: res.atelier.nom));

      // Lance la synchronisation initiale pour récupérer les fiches de l'atelier.
      await ref.read(syncControllerProvider.notifier).synchroniser();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Vous avez rejoint ${res.atelier.nom}.')),
        );
        Navigator.pop(context, true);
      }
    } on AtelierException catch (e) {
      if (mounted) {
        _avertir(e.message);
        setState(() => _traite = false);
      }
    } catch (e) {
      if (mounted) {
        _avertir('Impossible de rejoindre l\'atelier : $e');
        setState(() => _traite = false);
      }
    }
  }

  Future<bool> _confirmerInvitation(InvitationAtelier inv) async {
    final droits = inv.permissions.libellesActifs;
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('Rejoindre ${inv.atelierNom} ?'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Rôle attribué : ${inv.rolePreset.libelle}'),
                const SizedBox(height: 10),
                const Text('Permissions accordées :'),
                const SizedBox(height: 6),
                if (droits.isEmpty)
                  const Text('• Clients, mesures, commandes et agenda (sans prix ni suppression)')
                else
                  for (final d in droits) Text('• $d'),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Annuler'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Rejoindre'),
              ),
            ],
          ),
        ) ==
        true;
  }

  Future<void> _saisirLienManuellement() async {
    final controleurTexte = TextEditingController();
    final saisie = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Coller un lien d\'invitation'),
        content: TextField(
          controller: controleurTexte,
          decoration: const InputDecoration(
            labelText: 'Lien tailpro://join?...',
            hintText: 'Collez le lien partagé par le chef d\'atelier',
          ),
          minLines: 1,
          maxLines: 3,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controleurTexte.text.trim()),
            child: const Text('Valider'),
          ),
        ],
      ),
    );
    controleurTexte.dispose();
    if (saisie != null && saisie.isNotEmpty && mounted) {
      await _traiterChaine(saisie);
    }
  }

  void _avertir(String texte) {
    final maintenant = DateTime.now();
    if (_dernierAvertissement != null &&
        maintenant.difference(_dernierAvertissement!) < const Duration(seconds: 2)) {
      return;
    }
    _dernierAvertissement = maintenant;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texte)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Rejoindre un atelier'),
        actions: [
          IconButton(
            tooltip: 'Coller un lien',
            icon: const Icon(Icons.paste_outlined),
            onPressed: _traite ? null : _saisirLienManuellement,
          ),
          IconButton(
            tooltip: 'Lampe torche',
            icon: const Icon(Icons.flash_on_outlined),
            onPressed: _controleur.toggleTorch,
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controleur,
            onDetect: _surDetection,
            errorBuilder: (context, erreur) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Impossible d\'ouvrir la caméra (${erreur.errorCode.name}).',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _saisirLienManuellement,
                      icon: const Icon(Icons.paste_outlined),
                      label: const Text('Coller le lien d\'invitation'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IgnorePointer(
            child: Center(
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white, width: 3),
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 32,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'Scannez le QR code affiché sur le téléphone du chef d\'atelier.',
                    style: TextStyle(color: Colors.white),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  onPressed: _traite ? null : _saisirLienManuellement,
                  icon: const Icon(Icons.paste_outlined),
                  label: const Text('Coller un lien à la place'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
