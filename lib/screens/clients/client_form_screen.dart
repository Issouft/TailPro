import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/client.dart';
import '../../providers.dart';
import '../../services/contacts.dart';
import '../../services/photos.dart';

/// Création ou modification d'un client (F-C1). Renvoie l'id enregistré.
class ClientFormScreen extends ConsumerStatefulWidget {
  const ClientFormScreen({super.key, this.client});

  final Client? client;

  @override
  ConsumerState<ClientFormScreen> createState() => _ClientFormScreenState();
}

class _ClientFormScreenState extends ConsumerState<ClientFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _nom = TextEditingController(text: widget.client?.nom);
  late final _prenom = TextEditingController(text: widget.client?.prenom);
  late final _tel = TextEditingController(text: widget.client?.telephone);
  late final _quartier = TextEditingController(text: widget.client?.quartier);
  late final _note = TextEditingController(text: widget.client?.note);
  late String _sexe = widget.client?.sexe ?? 'F';
  late String? _photo = widget.client?.photo;
  bool _enCours = false;

  Future<void> _choisirPhoto() async {
    final chemin = await Photos.choisir(context);
    if (chemin != null) setState(() => _photo = chemin);
  }

  Future<void> _importerContact() async {
    final (statut, contact) = await ContactsService.choisir();
    if (!mounted) return;
    switch (statut) {
      case StatutImportContact.ok:
        if (contact == null) return;
        setState(() {
          if (contact.nom.isNotEmpty) _nom.text = contact.nom.toUpperCase();
          if (contact.prenom.isNotEmpty) _prenom.text = contact.prenom;
          if (contact.telephone.isNotEmpty) _tel.text = contact.telephone;
        });
      case StatutImportContact.permissionRefusee:
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Autorisez l\'accès aux contacts pour importer un client.')),
        );
      case StatutImportContact.indisponible:
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Import de contacts indisponible sur cet appareil.')),
        );
      case StatutImportContact.annule:
        break;
    }
  }

  @override
  void dispose() {
    for (final c in [_nom, _prenom, _tel, _quartier, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _enregistrer() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _enCours = true);
    final repo = ref.read(clientRepositoryProvider);

    // Règle 4.3 : un numéro déjà connu déclenche une alerte, pas un blocage.
    final doublons = await repo.doublonsTelephone(_tel.text, saufId: widget.client?.id);
    if (doublons.isNotEmpty && mounted) {
      final continuer = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.warning_amber),
          title: const Text('Numéro déjà enregistré'),
          content: Text('Ce numéro appartient déjà à :\n'
              '${doublons.map((c) => '• ${c.nomComplet}').join('\n')}\n\n'
              'Enregistrer quand même ?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Enregistrer')),
          ],
        ),
      );
      if (continuer != true) {
        setState(() => _enCours = false);
        return;
      }
    }

    final client = Client(
      id: widget.client?.id,
      nom: _nom.text.trim(),
      prenom: _prenom.text.trim(),
      telephone: _tel.text.trim(),
      sexe: _sexe,
      quartier: _quartier.text.trim(),
      photo: _photo,
      note: _note.text.trim(),
      archive: widget.client?.archive ?? false,
      creeLe: widget.client?.creeLe ?? DateTime.now(),
    );
    final id = await repo.enregistrer(client);
    if (widget.client?.photo != null && widget.client!.photo != _photo) {
      Photos.supprimer(widget.client!.photo);
    }
    if (!mounted) return;
    rafraichirClients(ref, id);
    Navigator.pop(context, id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.client == null ? 'Nouveau client' : 'Modifier le client')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: Stack(
                children: [
                  AvatarClient(
                    initiales: _nom.text.isEmpty ? '?' : _nom.text[0].toUpperCase(),
                    photo: _photo,
                    rayon: 44,
                  ),
                  Positioned(
                    right: -4,
                    bottom: -4,
                    child: IconButton.filledTonal(
                      tooltip: 'Photo du client',
                      icon: const Icon(Icons.photo_camera, size: 20),
                      onPressed: _choisirPhoto,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (widget.client == null) ...[
              OutlinedButton.icon(
                onPressed: _importerContact,
                icon: const Icon(Icons.contacts_outlined),
                label: const Text('Importer depuis les contacts'),
              ),
              const SizedBox(height: 12),
            ],
            TextFormField(
              controller: _nom,
              decoration: const InputDecoration(labelText: 'Nom *', prefixIcon: Icon(Icons.person)),
              textCapitalization: TextCapitalization.characters,
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Le nom est obligatoire' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _prenom,
              decoration: const InputDecoration(labelText: 'Prénom'),
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _tel,
              decoration: const InputDecoration(labelText: 'Téléphone', prefixIcon: Icon(Icons.phone)),
              keyboardType: TextInputType.phone,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]'))],
            ),
            const SizedBox(height: 16),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'F', label: Text('Femme'), icon: Icon(Icons.woman)),
                ButtonSegment(value: 'H', label: Text('Homme'), icon: Icon(Icons.man)),
              ],
              selected: {_sexe},
              onSelectionChanged: (s) => setState(() => _sexe = s.first),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _quartier,
              decoration: const InputDecoration(labelText: 'Quartier', prefixIcon: Icon(Icons.place)),
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _note,
              decoration: const InputDecoration(labelText: 'Note'),
              maxLines: 3,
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
