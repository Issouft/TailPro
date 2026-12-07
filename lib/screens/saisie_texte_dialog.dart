import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Boîte de dialogue avec un champ texte, qui renvoie le texte saisi
/// (sans espaces autour) ou null si l'utilisateur annule.
///
/// Le contrôleur vit dans l'état du dialogue : il n'est libéré qu'une fois
/// la boîte retirée de l'écran. Le libérer juste après `showDialog`
/// provoquait l'erreur « TextEditingController was used after being
/// disposed », car la boîte est encore affichée pendant l'animation de
/// fermeture.
Future<String?> saisirTexte(
  BuildContext context, {
  required String titre,
  required String libelle,
  String initial = '',
  String boutonOk = 'OK',
  String? suffixe,
  bool nombre = false,
}) async {
  final r = await showDialog<String>(
    context: context,
    builder: (_) => _SaisieTexteDialog(
      titre: titre,
      libelle: libelle,
      initial: initial,
      boutonOk: boutonOk,
      suffixe: suffixe,
      nombre: nombre,
    ),
  );
  return (r == null || r.isEmpty) ? null : r;
}

class _SaisieTexteDialog extends StatefulWidget {
  const _SaisieTexteDialog({
    required this.titre,
    required this.libelle,
    required this.initial,
    required this.boutonOk,
    required this.suffixe,
    required this.nombre,
  });

  final String titre;
  final String libelle;
  final String initial;
  final String boutonOk;
  final String? suffixe;
  final bool nombre;

  @override
  State<_SaisieTexteDialog> createState() => _SaisieTexteDialogState();
}

class _SaisieTexteDialogState extends State<_SaisieTexteDialog> {
  late final _ctrl = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _valider() => Navigator.pop(context, _ctrl.text.trim());

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.titre),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        textCapitalization:
            widget.nombre ? TextCapitalization.none : TextCapitalization.sentences,
        keyboardType: widget.nombre ? TextInputType.number : TextInputType.text,
        inputFormatters: widget.nombre ? [FilteringTextInputFormatter.digitsOnly] : null,
        decoration: InputDecoration(labelText: widget.libelle, suffixText: widget.suffixe),
        onSubmitted: (_) => _valider(),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(onPressed: _valider, child: Text(widget.boutonOk)),
      ],
    );
  }
}
