import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';

import '../../core/format.dart';
import '../../models/commande.dart';
import '../../providers.dart';
import '../../services/documents_pdf.dart';
import '../../services/qr_commande.dart';
import 'commande_detail_screen.dart';

/// Scanner de ticket / étiquette QR Tail Pro : ouvre directement la fiche commande.
class ScannerQrScreen extends ConsumerStatefulWidget {
  const ScannerQrScreen({super.key});

  @override
  ConsumerState<ScannerQrScreen> createState() => _ScannerQrScreenState();
}

class _ScannerQrScreenState extends ConsumerState<ScannerQrScreen> {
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

    final id = QrCommande.decoder(brut);
    if (id == null) {
      _avertir('Ce QR code n\'est pas un ticket Tail Pro.');
      return;
    }

    _traite = true;
    final commande = await ref.read(commandeRepositoryProvider).parId(id);
    if (!mounted) return;
    if (commande == null) {
      _traite = false;
      _avertir('Commande n° $id introuvable sur ce téléphone.');
      return;
    }
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => CommandeDetailScreen(commandeId: id)),
    );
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
        title: const Text('Scanner un ticket QR'),
        actions: [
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
                child: Text(
                  'Impossible d\'ouvrir l\'appareil photo (${erreur.errorCode.name}).',
                  textAlign: TextAlign.center,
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
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'Placez le QR code du reçu ou de l\'étiquette dans le cadre.',
                  style: TextStyle(color: Colors.white),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Affiche le QR code de la commande à l'écran avec impression / partage de l'étiquette PDF.
Future<void> afficherEtiquetteQr(BuildContext context, WidgetRef ref, Commande commande) async {
  final id = commande.id;
  if (id == null) return;
  final data = QrCommande.coder(id);
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Étiquette · Commande n° $id'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Fond blanc fixe requis pour la lisibilité optique du QR code en mode sombre.
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Theme.of(ctx).colorScheme.outlineVariant),
            ),
            child: SizedBox(
              width: 190,
              height: 190,
              child: PrettyQrView.data(
                data: data,
                decoration: const PrettyQrDecoration(
                  shape: PrettyQrSmoothSymbol(color: Colors.black),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(commande.clientNom, style: Theme.of(ctx).textTheme.titleMedium),
          Text(
            'Livraison : ${formatDateCourte(commande.dateRdv)}',
            style: Theme.of(ctx).textTheme.bodySmall,
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer')),
        OutlinedButton.icon(
          icon: const Icon(Icons.share_outlined),
          label: const Text('Partager PDF'),
          onPressed: () async {
            Navigator.pop(ctx);
            await _exporterEtiquette(context, ref, commande, imprimer: false);
          },
        ),
        FilledButton.icon(
          icon: const Icon(Icons.print_outlined),
          label: const Text('Imprimer'),
          onPressed: () async {
            Navigator.pop(ctx);
            await _exporterEtiquette(context, ref, commande, imprimer: true);
          },
        ),
      ],
    ),
  );
}

Future<void> _exporterEtiquette(
  BuildContext context,
  WidgetRef ref,
  Commande commande, {
  required bool imprimer,
}) async {
  try {
    final parametres = await ref.read(parametresRepositoryProvider).lire();
    final bytes = await DocumentsPdf.genererEtiquetteCommande(
      commande: commande,
      parametres: parametres,
    );
    final nom = 'etiquette_commande_${commande.id ?? 'nouvelle'}.pdf';
    if (imprimer) {
      await DocumentsPdf.imprimerPdf(bytes: bytes, nomDocument: nom);
    } else {
      await DocumentsPdf.partagerPdf(
        bytes: bytes,
        nomFichier: nom,
        sujet: 'Étiquette commande n° ${commande.id} · ${commande.clientNom}',
      );
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Impossible de générer l\'étiquette : $e')));
    }
  }
}
