import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../models/mesure.dart';

/// Affiche une prise de mesures en grille compacte (lecture seule).
class TableauMesures extends StatelessWidget {
  const TableauMesures({super.key, required this.prise});

  final PriseMesure prise;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${libellesGabarit[prise.gabarit] ?? prise.gabarit} · ${prise.libelleTypeVetement} · ${formatDateCourte(prise.date)}',
          style: theme.textTheme.labelLarge,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final v in prise.valeurs)
              Container(
                width: 150,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(v.libelle, style: theme.textTheme.bodySmall),
                    Text('${formatValeur(v.valeur)} ${v.unite}',
                        style: theme.textTheme.titleMedium),
                    if (v.remarque.isNotEmpty)
                      Text(v.remarque, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
          ],
        ),
        if (prise.remarque.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Remarque : ${prise.remarque}', style: theme.textTheme.bodyMedium),
        ],
      ],
    );
  }
}
