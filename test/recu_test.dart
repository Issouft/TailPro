import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tail_pro/core/format.dart';
import 'package:tail_pro/models/commande.dart';
import 'package:tail_pro/models/paiement.dart';
import 'package:tail_pro/models/parametres.dart';
import 'package:tail_pro/services/recu.dart';

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  const atelier = Parametres(nomAtelier: 'Atelier Awa', telephone: '70 00 00 00');

  Commande commande({int prix = 20000, StatutCommande statut = StatutCommande.enCours}) => Commande(
        id: 4,
        clientId: 1,
        clientNom: 'Fati KABORE',
        modelesNoms: 'Robe',
        dateCommande: DateTime(2026, 12, 3),
        dateRdv: DateTime(2026, 12, 24),
        prixTotal: prix,
        statut: statut,
      );

  Paiement paiement(int montant, MoyenPaiement moyen) =>
      Paiement(commandeId: 4, montant: montant, date: DateTime(2026, 12, 9), moyen: moyen);

  test('reçu avec un reste à payer', () {
    final t = texteRecu(commande(), [
      paiement(5000, MoyenPaiement.reprise),
      paiement(7000, MoyenPaiement.mobileMoney),
    ], atelier);
    expect(t, startsWith('*Atelier Awa*\nTél. : 70 00 00 00'));
    expect(t, contains('Commande n° 4\nClient : Fati KABORE\nModèle : Robe'));
    expect(t, contains('- Déjà versé : ${formatFcfa(5000)}'));
    expect(t, contains('- 09/12/2026 : ${formatFcfa(7000)} (Mobile money)'));
    expect(t, contains('Total versé : ${formatFcfa(12000)}'));
    expect(t, contains('*Reste à payer : ${formatFcfa(8000)}*'));
    expect(t, contains('Livraison prévue : ${formatDate(DateTime(2026, 12, 24))}'));
  });

  test('reçu d\'une commande soldée et livrée', () {
    final t = texteRecu(commande(statut: StatutCommande.livree),
        [paiement(20000, MoyenPaiement.especes)], atelier);
    expect(t, contains('*Commande entièrement payée*'));
    expect(t, isNot(contains('Reste à payer')));
    expect(t, isNot(contains('Livraison prévue')));
  });

  test('sans prix fixé : ni prix, ni reste, ni « entièrement payée »', () {
    final t = texteRecu(commande(prix: 0), [paiement(3000, MoyenPaiement.especes)], atelier);
    expect(t, contains('Total versé : ${formatFcfa(3000)}'));
    expect(t, isNot(contains('Prix total')));
    expect(t, isNot(contains('entièrement payée')));
  });
}
