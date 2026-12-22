import 'package:flutter_test/flutter_test.dart';
import 'package:tail_pro/core/database.dart';
import 'package:tail_pro/models/mesure.dart';
import 'package:tail_pro/models/rendez_vous.dart';
import 'package:tail_pro/providers.dart';

void main() {
  final champs = [
    for (var i = 0; i < AppDatabase.champsParDefaut.length; i++)
      ChampMesure(
        id: i + 1,
        libelle: AppDatabase.champsParDefaut[i].$1,
        gabarit: 'femme',
        ordre: i,
      ),
    const ChampMesure(
      id: 99,
      libelle: 'Tour de cheville',
      gabarit: 'femme',
      ordre: 99,
    ),
  ];

  test('filtrerChampsParVetement garde uniquement les champs pertinents + personnalisés', () {
    final pantalon = filtrerChampsParVetement(champs, 'pantalon').map((c) => c.libelle).toList();
    expect(pantalon, containsAll(['Taille', 'Bassin', 'Longueur pantalon', 'Bas de pantalon']));
    expect(pantalon, isNot(contains('Tour de cou')));
    expect(pantalon, isNot(contains('Longueur manche')));
    // Champ personnalisé conservé
    expect(pantalon, contains('Tour de cheville'));

    final chemise = filtrerChampsParVetement(champs, 'chemise').map((c) => c.libelle).toList();
    expect(chemise, containsAll(['Tour de cou', 'Épaules', 'Poitrine', 'Longueur manche']));
    expect(chemise, isNot(contains('Longueur pantalon')));

    final ensemble = filtrerChampsParVetement(champs, 'ensemble');
    expect(ensemble.length, champs.length);
  });

  test('Activite.nbRdvsPrevusAujourdhui exclut les RDV déjà faits', () {
    final a = Activite(
      aujourdhui: const [],
      enRetard: const [],
      pretes: const [],
      nbEnCours: 2,
      rdvsAujourdhui: [
        RendezVous(id: 1, clientId: 1, type: 'essayage', dateHeure: DateTime(2026, 12, 15, 10)),
        RendezVous(
          id: 2,
          clientId: 1,
          type: 'mesure',
          dateHeure: DateTime(2026, 12, 15, 14),
          statut: 'fait',
        ),
      ],
    );
    expect(a.nbRdvsPrevusAujourdhui, 1);
  });
}
