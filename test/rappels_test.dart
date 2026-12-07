import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tail_pro/core/database.dart';
import 'package:tail_pro/models/client.dart';
import 'package:tail_pro/models/commande.dart';
import 'package:tail_pro/models/parametres.dart';
import 'package:tail_pro/models/rendez_vous.dart';
import 'package:tail_pro/repositories/client_repository.dart';
import 'package:tail_pro/repositories/commande_repository.dart';
import 'package:tail_pro/repositories/parametres_repository.dart';
import 'package:tail_pro/repositories/rdv_repository.dart';
import 'package:tail_pro/services/notifications.dart';
import 'package:tail_pro/services/rappels.dart';

import 'faux_notificateur.dart';

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  // Samedi 5 décembre 2026, 9 h : le récapitulatif de 7 h 30 est déjà passé.
  final maintenant = DateTime(2026, 12, 5, 9);
  const p = Parametres(); // lundi → samedi, récap 7 h 30, rendez-vous 1 h avant

  Commande commande(String nom, DateTime rdv, {StatutCommande statut = StatutCommande.enCours}) =>
      Commande(
        clientId: 1,
        dateCommande: DateTime(2026, 11, 20),
        dateRdv: rdv,
        statut: statut,
        clientNom: nom,
      );

  RendezVous rdv(int id, DateTime quand, {String statut = 'prevu'}) => RendezVous(
        id: id,
        clientId: 1,
        type: 'essayage',
        dateHeure: quand,
        statut: statut,
        clientNom: 'Awa OUEDRAOGO',
      );

  List<Rappel> planifier({
    List<Commande> commandes = const [],
    List<RendezVous> rdvs = const [],
    Parametres parametres = p,
  }) =>
      planifierRappels(
        commandes: commandes,
        rendezVous: rdvs,
        parametres: parametres,
        maintenant: maintenant,
      );

  test('rien à faire : aucun rappel', () {
    expect(planifier(), isEmpty);
  });

  test('récapitulatif du matin le jour de la livraison', () {
    final r = planifier(commandes: [
      commande('Issa SAWADOGO', DateTime(2026, 12, 8)),
      commande('Awa OUEDRAOGO', DateTime(2026, 12, 8)),
    ]);
    // Le 8 au matin : 2 livraisons. Les jours suivants : les mêmes, en retard.
    final premier = r.first;
    expect(premier.quand, DateTime(2026, 12, 8, 7, 30));
    expect(premier.titre, '2 livraisons');
    expect(premier.corps, 'À livrer : Issa SAWADOGO, Awa OUEDRAOGO');
    final lendemain = r[1];
    expect(lendemain.quand, DateTime(2026, 12, 9, 7, 30));
    expect(lendemain.titre, '2 en retard');
  });

  test('retards : rappelés les jours de travail seulement', () {
    final r = planifier(commandes: [commande('Issa SAWADOGO', DateTime(2026, 12, 1))]);
    final jours = r.map((x) => x.quand.day).toList();
    // Le 5 (aujourd'hui) est déjà passé ; le dimanche 6 et le dimanche 13 sont fermés.
    expect(jours, [7, 8, 9, 10, 11, 12, 14, 15, 16, 17, 18]);
    expect(r.first.corps, 'En retard : Issa SAWADOGO');
  });

  test('commandes livrées ou annulées ignorées', () {
    expect(
      planifier(commandes: [
        commande('A', DateTime(2026, 12, 8), statut: StatutCommande.livree),
        commande('B', DateTime(2026, 12, 8), statut: StatutCommande.annulee),
      ]),
      isEmpty,
    );
  });

  test('rendez-vous : dans le récapitulatif et rappelé 1 h avant', () {
    final r = planifier(rdvs: [rdv(7, DateTime(2026, 12, 9, 10))]);
    expect(r, hasLength(2));
    final recap = r.firstWhere((x) => x.id < 100000);
    expect(recap.quand, DateTime(2026, 12, 9, 7, 30));
    expect(recap.titre, '1 rendez-vous');
    expect(recap.corps, '10:00 Essayage : Awa OUEDRAOGO');
    final avant = r.firstWhere((x) => x.id == 100007);
    expect(avant.quand, DateTime(2026, 12, 9, 9));
    expect(avant.titre, 'Essayage à 10:00');
  });

  test('rendez-vous fait, annulé ou déjà commencé : pas de rappel', () {
    expect(
      planifier(rdvs: [
        rdv(1, DateTime(2026, 12, 9, 10), statut: 'fait'),
        rdv(2, DateTime(2026, 12, 9, 10), statut: 'annule'),
      ]),
      isEmpty,
    );
    // Aujourd'hui à 9 h 30 : le rappel de 8 h 30 est passé, et le récapitulatif aussi.
    expect(planifier(rdvs: [rdv(3, DateTime(2026, 12, 5, 9, 30))]), isEmpty);
  });

  test('réglages : heure du matin, rappel des rendez-vous désactivé, tout coupé', () {
    final rdvs = [rdv(7, DateTime(2026, 12, 9, 10))];
    final r = planifier(rdvs: rdvs, parametres: p.copyWith(notifHeure: 6 * 60, notifRdvMinutes: 0));
    expect(r.single.quand, DateTime(2026, 12, 9, 6));
    expect(planifier(rdvs: rdvs, parametres: p.copyWith(notifActives: false)), isEmpty);
  });

  test('beaucoup de clients : noms abrégés', () {
    final r = planifier(commandes: [
      for (final n in ['A', 'B', 'C', 'D', 'E']) commande(n, DateTime(2026, 12, 8)),
    ]);
    expect(r.first.corps, 'À livrer : A, B, C et 2 autres');
  });

  test('service : lit la base et programme les rappels', () async {
    sqfliteFfiInit();
    final base = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    addTearDown(base.close);
    final clientId = await ClientRepository(base.db)
        .enregistrer(Client(nom: 'OUEDRAOGO', prenom: 'Awa', creeLe: DateTime(2026, 1, 1)));
    final demain = DateTime.now().add(const Duration(days: 1));
    await CommandeRepository(base.db).enregistrer(Commande(
      clientId: clientId,
      dateCommande: DateTime.now(),
      dateRdv: DateTime(demain.year, demain.month, demain.day),
    ));
    await RdvRepository(base.db).enregistrer(RendezVous(
      clientId: clientId,
      type: 'mesure',
      dateHeure: DateTime(demain.year, demain.month, demain.day, 15),
    ));

    final faux = FauxNotificateur();
    final service = RappelsService(
      commandes: CommandeRepository(base.db),
      rdvs: RdvRepository(base.db),
      parametres: ParametresRepository(base.db),
      notificateur: faux,
    );
    // Deux demandes rapprochées : un seul calcul supplémentaire.
    await Future.wait([service.replanifier(), service.replanifier(), service.replanifier()]);
    expect(faux.programmes, hasLength(2));
    final rappels = faux.programmes.last;
    final avant = rappels.singleWhere((r) => r.titre == 'Prise de mesures à 15:00');
    expect(avant.corps, 'Awa OUEDRAOGO');
    // Premier récapitulatif : demain matin (les suivants signalent le retard).
    final recap = rappels.where((r) => r.id < 100000).first;
    expect(recap.titre, '1 livraison · 1 rendez-vous');

    // Réglages enregistrés puis relus.
    final repo = ParametresRepository(base.db);
    await repo.enregistrer((await repo.lire()).copyWith(notifActives: false));
    await service.replanifier();
    expect(faux.programmes.last, isEmpty);
  });
}
