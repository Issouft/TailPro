import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/client.dart';
import '../../providers.dart';
import '../../services/photos.dart';
import 'client_form_screen.dart';

/// Choix d'un client (ou création) avant une commande ou un rendez-vous. Renvoie le client.
class ChoixClientScreen extends ConsumerStatefulWidget {
  const ChoixClientScreen({super.key, this.titre = 'Choisir le client'});

  final String titre;

  @override
  ConsumerState<ChoixClientScreen> createState() => _ChoixClientScreenState();
}

class _ChoixClientScreenState extends ConsumerState<ChoixClientScreen> {
  String _recherche = '';

  Future<void> _nouveau() async {
    final id = await Navigator.push<int>(
      context,
      MaterialPageRoute(builder: (_) => const ClientFormScreen()),
    );
    if (id == null) return;
    final client = await ref.read(clientRepositoryProvider).parId(id);
    if (client != null && mounted) Navigator.pop<Client>(context, client);
  }

  @override
  Widget build(BuildContext context) {
    final clients = ref.watch(clientsProvider(_recherche));
    return Scaffold(
      appBar: AppBar(title: Text(widget.titre)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Nom ou téléphone',
                prefixIcon: Icon(Icons.search),
                isDense: true,
              ),
              onChanged: (t) => setState(() => _recherche = t),
            ),
          ),
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person_add)),
            title: const Text('Nouveau client'),
            onTap: _nouveau,
          ),
          const Divider(height: 1),
          Expanded(
            child: clients.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Erreur : $e')),
              data: (liste) => ListView.builder(
                itemCount: liste.length,
                itemBuilder: (_, i) {
                  final c = liste[i];
                  return ListTile(
                    leading: AvatarClient(initiales: c.initiales, photo: c.photo),
                    title: Text(c.nomComplet),
                    subtitle: c.telephone.isEmpty ? null : Text(c.telephone),
                    onTap: () => Navigator.pop<Client>(context, c),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
