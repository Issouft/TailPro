import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tail_pro/core/format.dart';
import 'package:tail_pro/models/client.dart';
import 'package:tail_pro/models/commande.dart';
import 'package:tail_pro/models/mesure.dart';
import 'package:tail_pro/models/paiement.dart';
import 'package:tail_pro/models/parametres.dart';
import 'package:tail_pro/services/documents_pdf.dart';
import 'package:tail_pro/services/finances.dart';

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  final parametres = const Parametres(
    nomAtelier: 'Atelier Élégance',
    telephone: '70123456',
  );

  final commande = Commande(
    id: 12,
    clientId: 1,
    dateCommande: DateTime(2026, 12, 10),
    dateRdv: DateTime(2026, 12, 18),
    quantite: 2,
    prixTotal: 30000,
    avance: 10000,
    clientNom: 'Issa SAWADOGO',
    clientTelephone: '70000001',
    modelesNoms: 'Boubou brodé',
    tissus: const [Tissu(source: 'client', description: 'Bazin riche')],
  );

  test('texteRecuCommande masque les montants pour un employé', () {
    final admin = DocumentsPdf.texteRecuCommande(commande, parametres, afficherMontants: true);
    expect(admin, contains('ATELIER ÉLÉGANCE'));
    expect(admin, contains('BON DE COMMANDE N° 12'));
    expect(admin, contains('Prix total'));
    expect(admin, contains('Reste à payer'));

    final employe = DocumentsPdf.texteRecuCommande(commande, parametres, afficherMontants: false);
    expect(employe, contains('Issa SAWADOGO'));
    expect(employe, isNot(contains('Prix total')));
    expect(employe, isNot(contains('Reste à payer')));
  });

  test('reçu : détail des paiements, les plus anciens regroupés au-delà de 8', () {
    Paiement p(int montant, int jour, [MoyenPaiement moyen = MoyenPaiement.especes]) =>
        Paiement(commandeId: 12, montant: montant, date: DateTime(2026, 12, jour), moyen: moyen);

    final texte = DocumentsPdf.texteRecuCommande(commande, parametres,
        afficherMontants: true,
        paiements: [p(6000, 1, MoyenPaiement.reprise), p(4000, 11, MoyenPaiement.mobileMoney)]);
    expect(texte, contains('Paiements reçus :'));
    expect(texte, contains("- Versé avant l'historique : ${formatFcfa(6000)}"));
    expect(texte, contains('- 11/12/2026 · Mobile money : ${formatFcfa(4000)}'));
    expect(texte.indexOf('Prix total'), lessThan(texte.indexOf('Paiements reçus')));

    final dix = [for (var j = 1; j <= 10; j++) p(1000, j)];
    final long = DocumentsPdf.texteRecuCommande(commande, parametres,
        afficherMontants: true, paiements: dix);
    expect(long, contains('- 3 premiers paiements : ${formatFcfa(3000)}'));
    expect('· Espèces'.allMatches(long), hasLength(7));

    // Un employé ne voit ni montants ni paiements, même s'ils sont fournis.
    final employe = DocumentsPdf.texteRecuCommande(commande, parametres,
        afficherMontants: false, paiements: dix);
    expect(employe, isNot(contains('Paiements reçus')));
  });

  test('génère un PDF valide pour un reçu, une fiche de mesures et un bilan', () async {
    final recu = await DocumentsPdf.genererRecuCommande(
      commande: commande,
      parametres: parametres,
      afficherMontants: true,
      paiements: [
        for (var j = 1; j <= 12; j++)
          Paiement(commandeId: 12, montant: 1000, date: DateTime(2026, 12, j)),
      ],
    );
    expect(ascii.decode(recu.take(5).toList()), '%PDF-');

    final fiche = await DocumentsPdf.genererFicheMesures(
      client: Client(
        id: 1,
        nom: 'SAWADOGO',
        prenom: 'Issa',
        sexe: 'H',
        telephone: '70000001',
        quartier: 'Ouaga 2000',
        creeLe: DateTime(2026, 1, 1),
      ),
      prise: PriseMesure(
        id: 1,
        clientId: 1,
        gabarit: 'homme',
        date: DateTime(2026, 12, 10),
        remarque: 'Préfère ample',
        valeurs: const [
          ValeurMesure(champId: 1, valeur: 42, libelle: 'Tour de cou', unite: 'cm'),
          ValeurMesure(champId: 2, valeur: 48.5, libelle: 'Épaules', unite: 'cm'),
        ],
      ),
      parametres: parametres,
    );
    expect(ascii.decode(fiche.take(5).toList()), '%PDF-');

    final bilan = calculerBilanFinancier(
      [commande],
      periode: PeriodeFinances.mois,
      maintenant: DateTime(2026, 12, 14),
    );
    final rapport = await DocumentsPdf.genererBilanFinancier(
      bilan: bilan,
      periode: PeriodeFinances.mois,
      parametres: parametres,
      maintenant: DateTime(2026, 12, 14),
    );
    expect(ascii.decode(rapport.take(5).toList()), '%PDF-');
  });
}
