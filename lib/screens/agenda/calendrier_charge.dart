import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/format.dart';
import '../../models/parametres.dart';
import '../../providers.dart';
import '../commandes/commande_tile.dart';
import 'agenda_screen.dart';

/// Niveau de charge d'une journée par rapport à la capacité de l'atelier.
enum NiveauCharge { vide, disponible, charge, complet }

/// Calcule le niveau de charge d'un jour donné (fonction pure, testable).
NiveauCharge evaluerChargeJour(int nbLivraisons, int capaciteJour) {
  if (nbLivraisons <= 0) return NiveauCharge.vide;
  if (capaciteJour <= 0) return NiveauCharge.disponible;
  if (nbLivraisons >= capaciteJour) return NiveauCharge.complet;
  if (nbLivraisons * 10 >= capaciteJour * 7) return NiveauCharge.charge;
  return NiveauCharge.disponible;
}

/// Vue calendrier mensuel de l'agenda, indiquant la charge journalière de l'atelier.
class CalendrierCharge extends ConsumerStatefulWidget {
  const CalendrierCharge({super.key});

  @override
  ConsumerState<CalendrierCharge> createState() => _CalendrierChargeState();
}

class _CalendrierChargeState extends ConsumerState<CalendrierCharge> {
  late DateTime _mois = DateTime(DateTime.now().year, DateTime.now().month, 1);
  late DateTime _selection = jour(DateTime.now());

  static const _joursSemaine = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'];

  void _changerMois(int delta) {
    final cible = DateTime(_mois.year, _mois.month + delta, 1);
    setState(() {
      _mois = cible;
      _selection = cible;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final parametres = ref.watch(parametresProvider).value ?? const Parametres();
    final moisAsync = ref.watch(agendaMoisProvider(_mois));
    final aujourdhui = jour(DateTime.now());
    final titreMois = DateFormat('MMMM y', 'fr').format(_mois);

    final premierJour = _mois;
    final nbJoursMois = DateTime(_mois.year, _mois.month + 1, 0).day;
    final decalage = premierJour.weekday - 1; // 0 = lundi … 6 = dimanche
    final totalCases = ((decalage + nbJoursMois + 6) ~/ 7) * 7;

    return moisAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Erreur : $e')),
      data: (parJour) {
        final jourSelectionne = parJour[_selection];
        final nbLivraisonsSel = jourSelectionne?.livraisons.length ?? 0;
        final estOuvertSel = parametres.joursTravailles.contains(_selection.weekday) &&
            !parametres.joursFeries.contains(_selection);

        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
          children: [
            // En-tête du mois
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  tooltip: 'Mois précédent',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => _changerMois(-1),
                ),
                Text(
                  '${titreMois[0].toUpperCase()}${titreMois.substring(1)}',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                ),
                IconButton(
                  tooltip: 'Mois suivant',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () => _changerMois(1),
                ),
              ],
            ),
            const SizedBox(height: 4),

            // Jours de la semaine
            Row(
              children: [
                for (final j in _joursSemaine)
                  Expanded(
                    child: Center(
                      child: Text(
                        j,
                        style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),

            // Grille mensuelle
            Card(
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 7,
                    mainAxisSpacing: 4,
                    crossAxisSpacing: 4,
                    childAspectRatio: 0.92,
                  ),
                  itemCount: totalCases,
                  itemBuilder: (_, index) {
                    final numero = index - decalage + 1;
                    if (numero < 1 || numero > nbJoursMois) {
                      return const SizedBox.shrink();
                    }
                    final d = DateTime(_mois.year, _mois.month, numero);
                    final donnee = parJour[d];
                    final nbLiv = donnee?.livraisons.length ?? 0;
                    final nbRdv = donnee?.rendezVous.length ?? 0;
                    final ouvert = parametres.joursTravailles.contains(d.weekday) &&
                        !parametres.joursFeries.contains(d);
                    final charge = evaluerChargeJour(nbLiv, parametres.capaciteJour);
                    final estSel = d == _selection;
                    final estAuj = d == aujourdhui;

                    final couleurCharge = switch (charge) {
                      NiveauCharge.vide => null,
                      NiveauCharge.disponible => Colors.green.shade600,
                      NiveauCharge.charge => Colors.orange.shade700,
                      NiveauCharge.complet => cs.error,
                    };

                    return InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => _selection = d),
                      child: Container(
                        decoration: BoxDecoration(
                          color: estSel
                              ? cs.primaryContainer
                              : (!ouvert ? cs.surfaceContainerHighest.withValues(alpha: 0.6) : null),
                          borderRadius: BorderRadius.circular(8),
                          border: estAuj
                              ? Border.all(color: cs.primary, width: 1.5)
                              : (estSel ? Border.all(color: cs.primary) : null),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '$numero',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: estAuj || estSel ? FontWeight.bold : null,
                                color: estSel
                                    ? cs.onPrimaryContainer
                                    : (!ouvert ? cs.outline : null),
                              ),
                            ),
                            if (nbLiv > 0 || nbRdv > 0) ...[
                              const SizedBox(height: 2),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (couleurCharge != null)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: couleurCharge,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        '$nbLiv',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  if (nbRdv > 0) ...[
                                    if (couleurCharge != null) const SizedBox(width: 2),
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: cs.primary,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),

            // Légende compacte
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Wrap(
                spacing: 12,
                runSpacing: 4,
                alignment: WrapAlignment.center,
                children: [
                  _PastilleLegende(couleur: Colors.green.shade600, texte: 'Disponible'),
                  _PastilleLegende(couleur: Colors.orange.shade700, texte: 'Chargé'),
                  _PastilleLegende(couleur: cs.error, texte: 'Complet'),
                  _PastilleLegende(couleur: cs.primary, texte: 'RDV', rond: true),
                ],
              ),
            ),

            // Détail du jour sélectionné
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    formatJourRelatif(_selection),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Text(
                  !estOuvertSel
                      ? 'Atelier fermé'
                      : (parametres.capaciteJour > 0
                          ? '$nbLivraisonsSel / ${parametres.capaciteJour} livraisons'
                          : '$nbLivraisonsSel livraison(s)'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: parametres.capaciteJour > 0 && nbLivraisonsSel >= parametres.capaciteJour
                        ? cs.error
                        : cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (jourSelectionne == null ||
                (jourSelectionne.livraisons.isEmpty && jourSelectionne.rendezVous.isEmpty))
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Aucune livraison ni rendez-vous prévu ce jour.'),
                ),
              )
            else
              Card(
                child: Column(
                  children: [
                    for (final r in jourSelectionne.rendezVous) RdvTile(rdv: r),
                    for (final c in jourSelectionne.livraisons) CommandeTile(commande: c),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PastilleLegende extends StatelessWidget {
  const _PastilleLegende({required this.couleur, required this.texte, this.rond = false});

  final Color couleur;
  final String texte;
  final bool rond;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: rond ? 8 : 12,
            height: 8,
            decoration: BoxDecoration(
              color: couleur,
              borderRadius: BorderRadius.circular(rond ? 4 : 3),
            ),
          ),
          const SizedBox(width: 4),
          Text(texte, style: Theme.of(context).textTheme.labelSmall),
        ],
      );
}
