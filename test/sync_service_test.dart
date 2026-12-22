import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tail_pro/core/database.dart';
import 'package:tail_pro/models/client.dart';
import 'package:tail_pro/models/commande.dart';
import 'package:tail_pro/models/membre_atelier.dart';
import 'package:tail_pro/models/mesure.dart';
import 'package:tail_pro/models/modele.dart';
import 'package:tail_pro/models/paiement.dart';
import 'package:tail_pro/models/permissions.dart';
import 'package:tail_pro/repositories/client_repository.dart';
import 'package:tail_pro/repositories/commande_repository.dart';
import 'package:tail_pro/repositories/etat_synchro_repository.dart';
import 'package:tail_pro/repositories/mesure_repository.dart';
import 'package:tail_pro/repositories/modele_repository.dart';
import 'package:tail_pro/services/sync_service.dart';

void main() {
  sqfliteFfiInit();

  late Directory dossierTemp;
  late AppDatabase baseChef;
  late AppDatabase baseEmploye;
  late SyncBackendMemoire backend;
  late SyncService syncChef;
  late SyncService syncEmploye;

  setUp(() async {
    dossierTemp = Directory.systemTemp.createTempSync('tailpro_sync_test_');
    baseChef = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: p.join(dossierTemp.path, 'chef.db'),
    );
    baseEmploye = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: p.join(dossierTemp.path, 'employe.db'),
    );
    backend = SyncBackendMemoire();

    final etatChef = EtatSynchroRepository(baseChef.db);
    await etatChef.enregistrerMembre(
      const MembreAtelier(
        uid: 'chef-1',
        atelierId: 'at-1',
        nom: 'Chef',
        email: 'chef@tailpro.bf',
        rolePreset: RolePreset.chefAtelier,
        permissions: PermissionsAtelier.toutes,
        estProprietaire: true,
      ),
      atelierNom: 'Atelier Faso',
    );

    final etatEmp = EtatSynchroRepository(baseEmploye.db);
    await baseEmploye.viderDonneesAtelier();
    await etatEmp.enregistrerMembre(
      const MembreAtelier(
        uid: 'emp-1',
        atelierId: 'at-1',
        nom: 'Employé',
        email: 'emp@tailpro.bf',
        rolePreset: RolePreset.tailleur,
        permissions: PermissionsAtelier.aucune,
        estProprietaire: false,
      ),
      atelierNom: 'Atelier Faso',
    );

    syncChef = SyncService(db: baseChef.db, etatRepo: etatChef, backend: backend);
    syncEmploye = SyncService(db: baseEmploye.db, etatRepo: etatEmp, backend: backend);
  });

  tearDown(() async {
    await baseChef.close();
    await baseEmploye.close();
    if (dossierTemp.existsSync()) dossierTemp.deleteSync(recursive: true);
  });

  test('synchronise clients, mesures, modèles et commandes entre deux appareils', () async {
    // 1. Le chef crée un client, une prise de mesures, un modèle et une commande.
    final clientId = await ClientRepository(baseChef.db).enregistrer(
      Client(nom: 'OUEDRAOGO', prenom: 'Awa', telephone: '70112233', creeLe: DateTime(2026, 12, 1)),
    );
    final champ = (await MesureRepository(baseChef.db).champs('femme')).first;
    final priseId = await MesureRepository(baseChef.db).enregistrerPrise(
      PriseMesure(
        clientId: clientId,
        gabarit: 'femme',
        date: DateTime(2026, 12, 2),
        valeurs: [ValeurMesure(champId: champ.id!, valeur: 88.5)],
      ),
    );
    final modeleId = await ModeleRepository(baseChef.db).enregistrer(
      Modele(nom: 'Robe Bazin', categorie: 'Femme', prixIndicatif: 25000, creeLe: DateTime(2026, 12, 1)),
    );
    final cmdId = await CommandeRepository(baseChef.db).enregistrer(
      Commande(
        clientId: clientId,
        priseId: priseId,
        dateCommande: DateTime(2026, 12, 2),
        dateRdv: DateTime(2026, 12, 10),
        prixTotal: 25000,
        avance: 10000,
      ),
    );
    await CommandeRepository(baseChef.db).lierModele(cmdId, modeleId);

    // 2. Push depuis le téléphone du chef.
    final resPush = await syncChef.synchroniser();
    expect(resPush.envoyes, greaterThanOrEqualTo(4));
    expect(await syncChef.compterEnAttente(), 0);

    // 3. Pull sur le téléphone de l'employé.
    final resPull = await syncEmploye.synchroniser();
    expect(resPull.recus, greaterThanOrEqualTo(4));
    expect(await syncEmploye.compterEnAttente(), 0);

    final clientsEmp = await ClientRepository(baseEmploye.db).rechercher('');
    expect(clientsEmp, hasLength(1));
    expect(clientsEmp.single.nomComplet, 'Awa OUEDRAOGO');

    final cmdsEmp = await CommandeRepository(baseEmploye.db).liste(FiltreCommandes.toutes);
    expect(cmdsEmp, hasLength(1));
    expect(cmdsEmp.single.modelesNoms, 'Robe Bazin');

    final histEmp = await MesureRepository(baseEmploye.db).historique(clientsEmp.single.id!);
    expect(histEmp, hasLength(1));
    expect(histEmp.single.valeurs.single.valeur, 88.5);
  });

  test('propage une suppression (tombstone) sans la renvoyer en boucle', () async {
    final clientId = await ClientRepository(baseChef.db).enregistrer(
      Client(nom: 'KABORE', creeLe: DateTime(2026, 12, 1)),
    );
    await syncChef.synchroniser();
    await syncEmploye.synchroniser();
    expect(await ClientRepository(baseEmploye.db).rechercher(''), hasLength(1));

    // Suppression par le chef (qui a le droit supprimer).
    await ClientRepository(baseChef.db).supprimer(clientId);
    final pushSuppr = await syncChef.synchroniser();
    expect(pushSuppr.suppressionsEnvoyees, 1);

    // L'employé reçoit la suppression et ne la renvoie pas en boucle.
    final pullSuppr = await syncEmploye.synchroniser();
    expect(pullSuppr.suppressionsRecues, 1);
    expect(await ClientRepository(baseEmploye.db).rechercher(''), isEmpty);
    expect(await syncEmploye.compterEnAttente(), 0);
  });

  test('paiements : deux téléphones encaissent en même temps, aucun n\'est perdu', () async {
    final clientId = await ClientRepository(baseChef.db).enregistrer(
      Client(nom: 'SAWADOGO', creeLe: DateTime(2026, 12, 1)),
    );
    final cmdChef = await CommandeRepository(baseChef.db).enregistrer(Commande(
      clientId: clientId,
      dateCommande: DateTime(2026, 12, 2),
      dateRdv: DateTime(2026, 12, 10),
      prixTotal: 30000,
      avance: 10000,
    ));
    await syncChef.synchroniser();
    await syncEmploye.synchroniser();
    final cmdEmp =
        (await CommandeRepository(baseEmploye.db).liste(FiltreCommandes.toutes)).single;
    expect(cmdEmp.avance, 10000);
    expect(await syncEmploye.compterEnAttente(), 0);

    // Chacun encaisse de son côté avant la synchro suivante.
    await CommandeRepository(baseChef.db).encaisser(Paiement(
        commandeId: cmdChef, montant: 5000, date: DateTime(2026, 12, 5), encaissePar: 'Chef'));
    await CommandeRepository(baseEmploye.db).encaisser(Paiement(
        commandeId: cmdEmp.id!, montant: 2000, date: DateTime(2026, 12, 5),
        moyen: MoyenPaiement.mobileMoney));

    for (var i = 0; i < 2; i++) {
      await syncChef.synchroniser();
      await syncEmploye.synchroniser();
    }
    expect((await CommandeRepository(baseChef.db).parId(cmdChef))!.avance, 17000);
    expect((await CommandeRepository(baseEmploye.db).parId(cmdEmp.id!))!.avance, 17000);
    // Le cumul reçu ne renvoie rien en boucle.
    expect(await syncChef.compterEnAttente(), 0);
    expect(await syncEmploye.compterEnAttente(), 0);
    final cache = await baseEmploye.db.query('commandes', columns: ['avance']);
    expect(cache.single['avance'], 17000);
  });

  test('viderDonneesAtelier réinitialise les données métier', () async {
    await ClientRepository(baseChef.db).enregistrer(
      Client(nom: 'TRAORE', creeLe: DateTime(2026, 12, 1)),
    );
    expect(await baseChef.aDesDonneesMetier(), isTrue);
    await baseChef.viderDonneesAtelier();
    expect(await baseChef.aDesDonneesMetier(), isFalse);
  });
}
