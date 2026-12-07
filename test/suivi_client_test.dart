import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tail_pro/core/database.dart';
import 'package:tail_pro/models/client.dart';
import 'package:tail_pro/models/commande.dart';
import 'package:tail_pro/models/suivi_client.dart';
import 'package:tail_pro/repositories/client_repository.dart';
import 'package:tail_pro/repositories/commande_repository.dart';

void main() {
  final auj = DateTime(2026, 12, 5, 9);
  final demain = DateTime(2026, 12, 6);
  final hier = DateTime(2026, 12, 4);

  SuiviClient? suivi(List<(StatutCommande, DateTime)> c) => SuiviClient.depuis(c, auj);

  test('aucune commande : pas de statut', () {
    expect(suivi([]), isNull);
  });

  test('une commande : son propre statut', () {
    for (final s in StatutCommande.values) {
      expect(suivi([(s, demain)])!.statut, s);
    }
  });

  test('plusieurs commandes : prête > en couture > livrée', () {
    expect(
      suivi([
        (StatutCommande.livree, hier),
        (StatutCommande.enCours, demain),
      ])!.statut,
      StatutCommande.enCours,
    );
    expect(
      suivi([(StatutCommande.enCours, demain), (StatutCommande.prete, demain)])!.statut,
      StatutCommande.prete,
    );
    expect(
      suivi([(StatutCommande.livree, hier), (StatutCommande.annulee, hier)])!.statut,
      StatutCommande.livree,
    );
  });

  test('nombre de commandes en cours : livrées et annulées exclues', () {
    final s = suivi([
      (StatutCommande.enCours, demain),
      (StatutCommande.prete, demain),
      (StatutCommande.livree, hier),
      (StatutCommande.annulee, hier),
    ])!;
    expect(s.enCours, 2);
    expect(s.enRetard, isFalse);
  });

  test('retard : seulement pour une commande pas encore livrée', () {
    expect(suivi([(StatutCommande.enCours, hier)])!.enRetard, isTrue);
    expect(suivi([(StatutCommande.livree, hier)])!.enRetard, isFalse);
    // Livraison prévue aujourd'hui : pas encore en retard.
    expect(suivi([(StatutCommande.prete, DateTime(2026, 12, 5))])!.enRetard, isFalse);
  });

  test('lu depuis la base, client par client', () async {
    sqfliteFfiInit();
    final base = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    final clients = ClientRepository(base.db);
    final commandes = CommandeRepository(base.db);
    Future<int> client(String nom) =>
        clients.enregistrer(Client(nom: nom, creeLe: DateTime(2026, 12, 1)));
    Future<void> commande(int clientId, StatutCommande s, DateTime rdv) => commandes.enregistrer(
        Commande(clientId: clientId, dateCommande: DateTime(2026, 12, 1), dateRdv: rdv, statut: s));

    final awa = await client('Awa');
    final issa = await client('Issa');
    final sans = await client('Sans commande');
    await commande(awa, StatutCommande.livree, hier);
    await commande(awa, StatutCommande.enCours, demain);
    await commande(issa, StatutCommande.livree, hier);

    final r = await commandes.suiviParClient(auj);
    expect(r[awa]!.statut, StatutCommande.enCours);
    expect(r[awa]!.enCours, 1);
    expect(r[issa]!.statut, StatutCommande.livree);
    expect(r.containsKey(sans), isFalse);
    await base.close();
  });
}
