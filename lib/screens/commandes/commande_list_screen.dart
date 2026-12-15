import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/icons/app_icons.dart';
import '../../models/client.dart';
import '../../providers.dart';
import '../../repositories/commande_repository.dart';
import '../clients/choix_client_screen.dart';
import 'commande_detail_screen.dart';
import 'commande_form_screen.dart';
import 'commande_tile.dart';
import 'scanner_qr_screen.dart';

/// Démarre une commande : choix du client, formulaire, puis fiche de la commande.
Future<void> nouvelleCommande(BuildContext context, {Client? client}) async {
  final choisi = client ??
      await Navigator.push<Client>(
        context,
        MaterialPageRoute(builder: (_) => const ChoixClientScreen()),
      );
  if (choisi == null || !context.mounted) return;
  final id = await Navigator.push<int>(
    context,
    MaterialPageRoute(builder: (_) => CommandeFormScreen(client: choisi)),
  );
  if (id == null || !context.mounted) return;
  await Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => CommandeDetailScreen(commandeId: id)),
  );
}

class CommandeListScreen extends ConsumerStatefulWidget {
  const CommandeListScreen({super.key});

  @override
  ConsumerState<CommandeListScreen> createState() => _CommandeListScreenState();
}

class _CommandeListScreenState extends ConsumerState<CommandeListScreen> {
  FiltreCommandes _filtre = FiltreCommandes.enCours;

  @override
  Widget build(BuildContext context) {
    final commandes = ref.watch(commandesProvider(_filtre));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Commandes'),
        actions: [
          IconButton(
            tooltip: 'Scanner un ticket QR',
            icon: const Icon(Icons.qr_code_scanner),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ScannerQrScreen()),
            ),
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
                for (final f in FiltreCommandes.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(f.libelle),
                      selected: _filtre == f,
                      onSelected: (_) => setState(() => _filtre = f),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: commandes.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Erreur : $e')),
              data: (liste) => liste.isEmpty
                  ? Center(
                      child: Text(
                        _filtre == FiltreCommandes.enCours
                            ? 'Aucune commande en cours.\nAppuyez sur + pour en créer une.'
                            : 'Aucune commande.',
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.only(bottom: 96),
                      itemCount: liste.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) => CommandeTile(commande: liste[i]),
                    ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'fab_commandes',
        onPressed: () => nouvelleCommande(context),
        tooltip: 'Nouvelle commande',
        child: const Icon(AppIcons.addSimple),
      ),
    );
  }
}
