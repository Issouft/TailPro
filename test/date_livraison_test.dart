import 'package:flutter_test/flutter_test.dart';
import 'package:tail_pro/models/parametres.dart';
import 'package:tail_pro/services/date_livraison.dart';

/// Les 10 cas de test de la recette (règle 4.1).
/// Calendrier de référence : lundi 7 décembre 2026.
void main() {
  final lundi = DateTime(2026, 12, 7);
  const parDefaut = Parametres(); // lun–sam travaillés, 7 j, capacité 5, +1 j/pièce
  const calcul = CalculDateLivraison(parDefaut);

  test('1. délai par défaut (7 j ouvrés) en sautant le dimanche', () {
    final r = calcul.proposer(dateDepart: lundi);
    // mar 8 … sam 12 (5), dim 13 sauté, lun 14 (6), mar 15 (7)
    expect(r.date, DateTime(2026, 12, 15));
    expect(r.delaiJoursOuvres, 7);
  });

  test('2. le délai du modèle remplace le délai par défaut', () {
    final r = calcul.proposer(dateDepart: lundi, delaisModeles: [3]);
    expect(r.date, DateTime(2026, 12, 10));
  });

  test('3. plusieurs modèles : on retient le délai le plus long', () {
    final r = calcul.proposer(dateDepart: lundi, delaisModeles: [2, 5, null, 4]);
    expect(r.date, DateTime(2026, 12, 12));
  });

  test('4. modèles sans délai : délai par défaut', () {
    final r = calcul.proposer(dateDepart: lundi, delaisModeles: [null, null]);
    expect(r.delaiJoursOuvres, 7);
  });

  test('5. quantité : +1 jour par pièce supplémentaire', () {
    final r = calcul.proposer(dateDepart: lundi, delaisModeles: [3], quantite: 3);
    expect(r.delaiJoursOuvres, 5);
    expect(r.date, DateTime(2026, 12, 12));
  });

  test('6. jour férié sauté (Noël)', () {
    final p = Parametres(joursFeries: {DateTime(2026, 12, 25)});
    final r = CalculDateLivraison(p).proposer(
      dateDepart: DateTime(2026, 12, 21), delaisModeles: [4]);
    // mar 22, mer 23, jeu 24, ven 25 férié, sam 26
    expect(r.date, DateTime(2026, 12, 26));
  });

  test('7. jours de repos de l\'atelier (lundi au vendredi seulement)', () {
    const p = Parametres(joursTravailles: {1, 2, 3, 4, 5});
    final r = const CalculDateLivraison(p).proposer(
      dateDepart: DateTime(2026, 12, 10), delaisModeles: [2]);
    // jeu 10 → ven 11, (sam, dim sautés), lun 14
    expect(r.date, DateTime(2026, 12, 14));
  });

  test('8. atelier complet ce jour-là : premier jour ouvré libre', () {
    final r = calcul.proposer(
      dateDepart: lundi,
      delaisModeles: [5], // sam 12
      livraisonsPrevues: {
        DateTime(2026, 12, 12): 5,
        DateTime(2026, 12, 14): 5,
      },
    );
    // sam 12 plein, dim 13 sauté, lun 14 plein → mar 15
    expect(r.date, DateTime(2026, 12, 15));
    expect(r.details.last, contains('complet'));
  });

  test('9. période de forte demande : jours ajoutés', () {
    final c = CalculDateLivraison(parDefaut, periodes: [
      PeriodeForteDemande(
        libelle: 'Fêtes', debut: DateTime(2026, 12, 1), fin: DateTime(2026, 12, 31), joursSupp: 3),
    ]);
    final r = c.proposer(dateDepart: lundi, delaisModeles: [2]);
    expect(r.delaiJoursOuvres, 5);
    expect(r.date, DateTime(2026, 12, 12));
  });

  test('10. date manuelle : avertissements sans blocage', () {
    final calculee = DateTime(2026, 12, 15);
    expect(calcul.avertissementsDateManuelle(DateTime(2026, 12, 16), dateCalculee: calculee), isEmpty);

    final plusTot = calcul.avertissementsDateManuelle(DateTime(2026, 12, 10), dateCalculee: calculee);
    expect(plusTot.single, contains('plus tôt'));

    final dimanche = calcul.avertissementsDateManuelle(DateTime(2026, 12, 20));
    expect(dimanche.single, contains('pas un jour de travail'));

    final plein = calcul.avertissementsDateManuelle(
      DateTime(2026, 12, 17), livraisonsPrevues: {DateTime(2026, 12, 17): 5});
    expect(plein.single, contains('5 livraison'));
  });

  test('11. le délai part de la date de prise de mesures', () {
    // Mesures prises le jeudi 3 déc., commande passée le lundi 7.
    final r = calcul.proposer(
      dateDepart: DateTime(2026, 12, 3),
      delaisModeles: [3],
      auPlusTot: lundi,
    );
    // ven 4, sam 5, (dim 6), lun 7 → livrable dès le lundi 7.
    expect(r.date, DateTime(2026, 12, 7));
  });

  test('12. mesures trop anciennes : délai recompté à partir d\'aujourd\'hui', () {
    final r = calcul.proposer(
      dateDepart: DateTime(2026, 6, 1),
      delaisModeles: [3],
      auPlusTot: lundi,
    );
    expect(r.date, DateTime(2026, 12, 10));
    expect(r.details.last, contains('anciennes'));
  });

  test('13. période de forte demande évaluée à la date des mesures', () {
    final c = CalculDateLivraison(parDefaut, periodes: [
      PeriodeForteDemande(
        libelle: 'Tabaski', debut: DateTime(2026, 12, 1), fin: DateTime(2026, 12, 5), joursSupp: 2),
    ]);
    expect(c.proposer(dateDepart: DateTime(2026, 12, 4), delaisModeles: [2]).delaiJoursOuvres, 4);
    expect(c.proposer(dateDepart: lundi, delaisModeles: [2]).delaiJoursOuvres, 2);
  });

  test('aucun jour travaillé coché : pas de boucle infinie', () {
    const p = Parametres(joursTravailles: {});
    final r = const CalculDateLivraison(p).proposer(dateDepart: lundi, delaisModeles: [1]);
    expect(r.date, DateTime(2026, 12, 8));
  });
}
