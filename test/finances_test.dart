import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tail_pro/models/commande.dart';
import 'package:tail_pro/services/finances.dart';

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  Commande commande({
    required int id,
    required DateTime dateCommande,
    required DateTime dateRdv,
    int prixTotal = 10000,
    int avance = 5000,
    StatutCommande statut = StatutCommande.enCours,
    String clientNom = 'Awa OUEDRAOGO',
    String modelesNoms = 'Boubou',
    int quantite = 1,
  }) =>
      Commande(
        id: id,
        clientId: 1,
        dateCommande: dateCommande,
        dateRdv: dateRdv,
        prixTotal: prixTotal,
        avance: avance,
        statut: statut,
        clientNom: clientNom,
        modelesNoms: modelesNoms,
        quantite: quantite,
      );

  test('calcule le chiffre d\'affaires, encaissements, impayés et top modèles', () {
    final maintenant = DateTime(2026, 12, 14);
    final liste = [
      // Dans le mois, impayée (reste 10 000)
      commande(
        id: 1,
        dateCommande: DateTime(2026, 12, 10),
        dateRdv: DateTime(2026, 12, 12), // en retard
        prixTotal: 25000,
        avance: 15000,
        modelesNoms: 'Boubou, Chemise',
        quantite: 2,
      ),
      // Dans le mois, livrée et soldée
      commande(
        id: 2,
        dateCommande: DateTime(2026, 12, 5),
        dateRdv: DateTime(2026, 12, 8),
        prixTotal: 15000,
        avance: 15000,
        statut: StatutCommande.livree,
        modelesNoms: 'Boubou',
      ),
      // Annulée : exclue du CA et des impayés
      commande(
        id: 3,
        dateCommande: DateTime(2026, 12, 6),
        dateRdv: DateTime(2026, 12, 15),
        prixTotal: 50000,
        avance: 0,
        statut: StatutCommande.annulee,
      ),
      // Mois précédent : exclue du filtre "Ce mois", présente dans "Cette année"
      commande(
        id: 4,
        dateCommande: DateTime(2026, 11, 15),
        dateRdv: DateTime(2026, 11, 20),
        prixTotal: 30000,
        avance: 10000,
        statut: StatutCommande.livree,
        modelesNoms: 'Robe',
      ),
    ];

    final mois = calculerBilanFinancier(
      liste,
      periode: PeriodeFinances.mois,
      maintenant: maintenant,
    );
    expect(mois.chiffreAffaires, 40000);
    expect(mois.encaisse, 30000);
    expect(mois.resteAEncaisser, 10000);
    expect(mois.nbCommandes, 2);
    expect(mois.nbLivrees, 1);
    expect(mois.nbEnRetard, 1);
    expect(mois.impayes.map((c) => c.id), [1]);
    expect(mois.topModeles.first, ('Boubou', 3));
    expect(mois.evolutionMensuelle.length, 6);
    expect(mois.evolutionMensuelle.last.total, 40000);
    expect(mois.evolutionMensuelle[4].total, 30000);

    final annee = calculerBilanFinancier(
      liste,
      periode: PeriodeFinances.annee,
      maintenant: maintenant,
    );
    expect(annee.chiffreAffaires, 70000);
    expect(annee.resteAEncaisser, 30000);
    // Tri des impayés par reste décroissant : commande 4 (20 000) avant commande 1 (10 000).
    expect(annee.impayes.map((c) => c.id), [4, 1]);
  });

  test('exporte les commandes en CSV avec BOM UTF-8 et échappement', () {
    final csv = exporterCommandesCsv([
      commande(
        id: 7,
        dateCommande: DateTime(2026, 12, 10),
        dateRdv: DateTime(2026, 12, 18),
        clientNom: 'Awa; "Test"',
        prixTotal: 20000,
        avance: 5000,
      ),
    ]);
    expect(csv.startsWith('\uFEFF'), isTrue);
    expect(csv, contains('N°;Date commande;Client'));
    expect(csv, contains('"Awa; ""Test"""'));
    expect(csv, contains(';20000;5000;15000'));
  });
}
