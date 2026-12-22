import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../models/paiement.dart';

/// Ce qui a été saisi dans la boîte « Encaisser un paiement ».
typedef Encaissement = ({int montant, MoyenPaiement moyen, DateTime date});

/// Demande le montant (le [reste] est proposé), le moyen et la date.
/// Renvoie null si l'utilisateur annule.
Future<Encaissement?> saisirEncaissement(BuildContext context, {required int reste}) =>
    showDialog<Encaissement>(
      context: context,
      builder: (_) => _EncaissementDialog(reste: reste),
    );

/// Espèces, mobile money ou autre.
class ChoixMoyenPaiement extends StatelessWidget {
  const ChoixMoyenPaiement({super.key, required this.moyen, required this.onChange});

  final MoyenPaiement moyen;
  final ValueChanged<MoyenPaiement> onChange;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        children: [
          for (final m in MoyenPaiement.choix)
            ChoiceChip(
              label: Text(m.libelle),
              selected: m == moyen,
              onSelected: (_) => onChange(m),
            ),
        ],
      );
}

class _EncaissementDialog extends StatefulWidget {
  const _EncaissementDialog({required this.reste});

  final int reste;

  @override
  State<_EncaissementDialog> createState() => _EncaissementDialogState();
}

class _EncaissementDialogState extends State<_EncaissementDialog> {
  late final _montant = TextEditingController(text: '${widget.reste}');
  MoyenPaiement _moyen = MoyenPaiement.especes;
  DateTime _date = DateTime.now();
  String? _erreur;

  @override
  void dispose() {
    _montant.dispose();
    super.dispose();
  }

  Future<void> _choisirDate() async {
    final maintenant = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(maintenant.year - 5),
      lastDate: maintenant,
      helpText: 'Date du paiement',
    );
    if (d != null && mounted) setState(() => _date = d);
  }

  void _valider() {
    final montant = lireMontant(_montant.text) ?? 0;
    if (montant <= 0) {
      setState(() => _erreur = 'Saisissez un montant');
    } else if (montant > widget.reste) {
      setState(() => _erreur = 'Reste à payer : ${formatFcfa(widget.reste)}');
    } else {
      Navigator.pop(context, (montant: montant, moyen: _moyen, date: _date));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Encaisser un paiement'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _montant,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: 'Montant',
                suffixText: 'FCFA',
                errorText: _erreur,
              ),
              onSubmitted: (_) => _valider(),
            ),
            const SizedBox(height: 12),
            ChoixMoyenPaiement(moyen: _moyen, onChange: (m) => setState(() => _moyen = m)),
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: _choisirDate,
              icon: const Icon(Icons.event),
              label: Text('Payé le ${formatDateCourte(_date)}'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
          FilledButton(onPressed: _valider, child: const Text('Encaisser')),
        ],
      );
}
