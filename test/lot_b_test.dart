import 'package:flutter_test/flutter_test.dart';
import 'package:tail_pro/screens/agenda/calendrier_charge.dart';
import 'package:tail_pro/services/contacts.dart';

void main() {
  group('evaluerChargeJour', () {
    test('retourne vide, disponible, charge et complet selon la capacité', () {
      expect(evaluerChargeJour(0, 5), NiveauCharge.vide);
      expect(evaluerChargeJour(2, 5), NiveauCharge.disponible);
      expect(evaluerChargeJour(4, 5), NiveauCharge.charge);
      expect(evaluerChargeJour(5, 5), NiveauCharge.complet);
      expect(evaluerChargeJour(7, 5), NiveauCharge.complet);
      // Capacité 0 = pas de limite
      expect(evaluerChargeJour(10, 0), NiveauCharge.disponible);
    });
  });

  group('decouperNomContact', () {
    test('utilise les champs structurés nom/prénom en priorité', () {
      final c = decouperNomContact(
        displayName: 'Ignoré',
        firstName: 'Awa',
        lastName: 'Ouedraogo',
        telephone: ' +226 70 11 22 33 ',
      );
      expect(c.nom, 'Ouedraogo');
      expect(c.prenom, 'Awa');
      expect(c.telephone, '+226 70 11 22 33');
    });

    test('découpe displayName si les champs structurés sont absents', () {
      final c = decouperNomContact(displayName: 'Issa Sawadogo Junior');
      expect(c.prenom, 'Issa');
      expect(c.nom, 'Sawadogo Junior');

      final seul = decouperNomContact(displayName: 'Moussa');
      expect(seul.nom, 'Moussa');
      expect(seul.prenom, '');
    });
  });
}
