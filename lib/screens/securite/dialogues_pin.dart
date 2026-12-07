import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/utilisateur.dart';
import '../../services/code_pin.dart';

/// Demande un nouveau code PIN, tapé deux fois. Renvoie le code, ou null.
Future<String?> choisirPin(BuildContext context, {String titre = 'Nouveau code PIN', String? pour}) async {
  final r = await showDialog<NouveauCompte>(
    context: context,
    builder: (_) => _FichePinDialog(titre: titre, pour: pour, avecNom: false),
  );
  return r?.pin;
}

typedef NouveauCompte = ({String nom, String role, String pin});

/// Nom, rôle et code PIN d'un nouveau compte. Renvoie null si annulé.
Future<NouveauCompte?> saisirNouveauCompte(BuildContext context) => showDialog<NouveauCompte>(
      context: context,
      builder: (_) => const _FichePinDialog(titre: 'Nouveau compte', avecNom: true),
    );

/// Les contrôleurs vivent dans l'état du dialogue (voir saisie_texte_dialog.dart).
class _FichePinDialog extends StatefulWidget {
  const _FichePinDialog({required this.titre, required this.avecNom, this.pour});

  final String titre;
  final bool avecNom;
  final String? pour;

  @override
  State<_FichePinDialog> createState() => _FichePinDialogState();
}

class _FichePinDialogState extends State<_FichePinDialog> {
  final _nom = TextEditingController();
  final _pin = TextEditingController();
  final _confirmation = TextEditingController();
  String _role = Utilisateur.roleEmploye;
  String? _erreur;

  @override
  void dispose() {
    _nom.dispose();
    _pin.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  void _valider() {
    final nom = _nom.text.trim();
    String? erreur;
    if (widget.avecNom && nom.isEmpty) {
      erreur = 'Indiquez un nom.';
    } else if (!CodePin.valide(_pin.text)) {
      erreur = 'Le code PIN doit avoir de ${CodePin.longueurMin} à ${CodePin.longueurMax} chiffres.';
    } else if (_pin.text != _confirmation.text) {
      erreur = 'Les deux codes ne sont pas identiques.';
    }
    if (erreur != null) {
      setState(() => _erreur = erreur);
      return;
    }
    Navigator.pop<NouveauCompte>(context, (nom: nom, role: _role, pin: _pin.text));
  }

  Widget _champPin(TextEditingController c, String libelle) => TextField(
        controller: c,
        obscureText: true,
        keyboardType: TextInputType.number,
        maxLength: CodePin.longueurMax,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: libelle, counterText: ''),
        onSubmitted: (_) => _valider(),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.titre),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.pour != null) ...[
              Text(widget.pour!),
              const SizedBox(height: 12),
            ],
            if (widget.avecNom) ...[
              TextField(
                controller: _nom,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Nom'),
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: Utilisateur.roleEmploye, label: Text('Employé')),
                  ButtonSegment(value: Utilisateur.roleAdmin, label: Text('Administrateur')),
                ],
                selected: {_role},
                onSelectionChanged: (s) => setState(() => _role = s.first),
              ),
              const SizedBox(height: 12),
            ],
            _champPin(_pin, 'Code PIN (${CodePin.longueurMin} à ${CodePin.longueurMax} chiffres)'),
            const SizedBox(height: 12),
            _champPin(_confirmation, 'Retapez le code PIN'),
            if (_erreur != null) ...[
              const SizedBox(height: 8),
              Text(_erreur!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(onPressed: _valider, child: const Text('Valider')),
      ],
    );
  }
}

/// Montre le code de secours d'un administrateur, une seule fois.
Future<void> montrerCodeSecours(BuildContext context, String code) => showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.key),
        title: const Text('Code de secours'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SelectableText(
              code,
              style: Theme.of(ctx).textTheme.headlineMedium?.copyWith(letterSpacing: 2),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            const Text(
              'Recopiez ce code sur papier et rangez-le hors du téléphone. '
              'Si vous oubliez votre code PIN, c\'est le seul moyen d\'en choisir un nouveau.\n\n'
              'Il ne sera plus affiché.',
            ),
          ],
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Je l\'ai noté')),
        ],
      ),
    );
