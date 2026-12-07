import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tail_pro/core/database.dart';
import 'package:tail_pro/models/client.dart';
import 'package:tail_pro/models/commande.dart';
import 'package:tail_pro/repositories/client_repository.dart';
import 'package:tail_pro/repositories/commande_repository.dart';
import 'package:tail_pro/services/sauvegarde.dart';

/// Un « téléphone » : sa base et ses dossiers, dans un dossier temporaire.
class Telephone {
  Telephone(String racine)
      : sauvegarde = Sauvegarde(
          cheminBase: p.join(racine, 'bases', 'tail_pro.db'),
          dossierPhotos: p.join(racine, 'documents', 'photos'),
          dossierTravail: p.join(racine, 'cache', 'sauvegardes'),
          dossierSecours: p.join(racine, 'documents', 'sauvegardes'),
        );

  final Sauvegarde sauvegarde;

  Future<AppDatabase> ouvrir(String chemin) async {
    await Directory(p.dirname(chemin)).create(recursive: true);
    return AppDatabase.open(factory: databaseFactoryFfi, path: chemin);
  }

  Future<AppDatabase> base() => ouvrir(sauvegarde.cheminBase);

  /// Enregistre une « photo » dans le dossier de l'appli et renvoie son chemin.
  Future<String> photo(String nom, String contenu) async {
    await Directory(sauvegarde.dossierPhotos).create(recursive: true);
    final f = File(p.join(sauvegarde.dossierPhotos, nom));
    await f.writeAsString(contenu);
    return f.path;
  }
}

void main() {
  late Directory tmp;
  late Telephone a;
  late Telephone b;

  setUpAll(sqfliteFfiInit);
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('tail_pro_sauvegarde_');
    a = Telephone(p.join(tmp.path, 'a'));
    b = Telephone(p.join(tmp.path, 'b'));
  });
  tearDown(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  test('sauvegarde sur un téléphone, restauration sur un autre', () async {
    // Téléphone A : une cliente avec photo, une commande avec photo du modèle et du tissu.
    final baseA = await a.base();
    final photoCliente = await a.photo('1.jpg', 'visage');
    final photoModele = await a.photo('2.jpg', 'robe');
    final photoTissu = await a.photo('3.jpg', 'wax');
    final awa = await ClientRepository(baseA.db).enregistrer(Client(
      nom: 'OUEDRAOGO',
      prenom: 'Awa',
      photo: photoCliente,
      creeLe: DateTime(2026, 1, 1),
    ));
    await CommandeRepository(baseA.db).enregistrer(Commande(
      clientId: awa,
      dateCommande: DateTime(2026, 12, 1),
      dateRdv: DateTime(2026, 12, 10),
      photosModele: [photoModele],
      tissus: [Tissu(photo: photoTissu, description: 'pagne')],
      prixTotal: 15000,
    ));
    await baseA.db.update('parametres', {'nom_atelier': 'Atelier Awa'});

    final zip = await a.sauvegarde.creer(baseA.db, maintenant: DateTime(2026, 12, 5, 9, 30));
    expect(p.basename(zip.path), 'tail_pro_2026-12-05_0930.zip');
    // La base reste utilisable après la sauvegarde.
    expect(await ClientRepository(baseA.db).rechercher(''), hasLength(1));
    await baseA.close();

    // Téléphone B : déjà d'autres données, qui seront remplacées.
    final baseB = await b.base();
    final ancienne = await b.photo('99.jpg', 'ancienne');
    await ClientRepository(baseB.db).enregistrer(
        Client(nom: 'SAWADOGO', prenom: 'Issa', photo: ancienne, creeLe: DateTime(2026, 1, 1)));

    final info = await b.sauvegarde.lire(zip.path);
    expect(info.date, DateTime(2026, 12, 5, 9, 30));
    expect(info.atelier, 'Atelier Awa');
    expect([info.clients, info.commandes, info.photos], [1, 1, 3]);

    await baseB.close();
    final restauree = await b.sauvegarde.restaurer(zip.path, ouvrir: b.ouvrir);
    addTearDown(restauree.close);

    final clients = await ClientRepository(restauree.db).rechercher('');
    expect(clients.single.prenom, 'Awa');
    // Les chemins pointent vers les photos de B, qui existent et ont le bon contenu.
    expect(p.dirname(clients.single.photo!), b.sauvegarde.dossierPhotos);
    expect(await File(clients.single.photo!).readAsString(), 'visage');
    final commande = (await CommandeRepository(restauree.db).parClient(clients.single.id!)).single;
    expect(await File(commande.photosModele.single).readAsString(), 'robe');
    expect(await File(commande.tissus.single.photo!).readAsString(), 'wax');
    expect(commande.tissus.single.description, 'pagne');
    expect(commande.prixTotal, 15000);
    // Les anciennes photos de B ont disparu avec ses anciennes données.
    expect(await File(ancienne).exists(), isFalse);
    expect((await restauree.db.query('parametres')).single['nom_atelier'], 'Atelier Awa');
  });

  test('copie avant restauration, puis retour en arrière', () async {
    final base = await a.base();
    await ClientRepository(base.db)
        .enregistrer(Client(nom: 'SAWADOGO', prenom: 'Issa', creeLe: DateTime(2026, 1, 1)));
    final s = a.sauvegarde;
    await s.creer(base.db, cible: s.copieAvantRestauration);

    // Une autre sauvegarde (vide) est restaurée…
    final autre = await b.base();
    final zipVide = await b.sauvegarde.creer(autre.db);
    await autre.close();
    await base.close();
    var restauree = await s.restaurer(zipVide.path, ouvrir: a.ouvrir);
    expect(await ClientRepository(restauree.db).rechercher(''), isEmpty);
    await restauree.close();

    // … puis on revient en arrière.
    restauree = await s.restaurer(s.copieAvantRestauration, ouvrir: a.ouvrir);
    addTearDown(restauree.close);
    expect((await ClientRepository(restauree.db).rechercher('')).single.prenom, 'Issa');
  });

  test('date de la dernière sauvegarde', () async {
    expect(await a.sauvegarde.derniereSauvegarde(), isNull);
    await a.sauvegarde.noterSauvegarde(DateTime(2026, 12, 5, 9, 30));
    expect(await a.sauvegarde.derniereSauvegarde(), DateTime(2026, 12, 5, 9, 30));
  });

  group('fichiers refusés', () {
    Future<String> zipAvec(Map<String, String> fichiers) async {
      await Directory(tmp.path).create(recursive: true);
      final chemin = p.join(tmp.path, 'essai_${fichiers.length}.zip');
      final archive = Archive();
      for (final e in fichiers.entries) {
        archive.addFile(ArchiveFile.bytes(e.key, utf8.encode(e.value)));
      }
      await File(chemin).writeAsBytes(ZipEncoder().encodeBytes(archive));
      return chemin;
    }

    String info({int version = 1}) => jsonEncode({
          'date': '2026-12-05T09:30:00.000',
          'version_base': version,
          'dossier_photos': '/ailleurs/photos',
        });

    test('pas un zip', () async {
      final f = File(p.join(tmp.path, 'photo.jpg'))..writeAsStringSync('pas un zip');
      expect(
        a.sauvegarde.lire(f.path),
        throwsA(isA<SauvegardeInvalide>()
            .having((e) => e.message, 'message', contains('pas une sauvegarde'))),
      );
    });

    test('zip sans base', () async {
      final zip = await zipAvec({'sauvegarde.json': info()});
      expect(a.sauvegarde.lire(zip), throwsA(isA<SauvegardeInvalide>()));
    });

    test('version plus récente que l\'appli', () async {
      final zip = await zipAvec({
        'sauvegarde.json': info(version: AppDatabase.version + 1),
        'tail_pro.db': 'x',
      });
      expect(
        a.sauvegarde.lire(zip),
        throwsA(isA<SauvegardeInvalide>()
            .having((e) => e.message, 'message', contains('plus récente'))),
      );
    });

    test('noms dangereux : rien n\'est écrit hors du dossier de l\'appli', () async {
      // Une vraie base, plus des fichiers aux noms piégés.
      final base = await b.base();
      await base.close();
      final archive = Archive()
        ..addFile(ArchiveFile.bytes('sauvegarde.json', utf8.encode(info(version: AppDatabase.version))))
        ..addFile(ArchiveFile.bytes('tail_pro.db', await File(b.sauvegarde.cheminBase).readAsBytes()))
        ..addFile(ArchiveFile.bytes('photos/../../../piege.txt', utf8.encode('piège')))
        ..addFile(ArchiveFile.bytes('../dehors.txt', utf8.encode('dehors')));
      final zip = p.join(tmp.path, 'piege.zip');
      await File(zip).writeAsBytes(ZipEncoder().encodeBytes(archive));

      final restauree = await a.sauvegarde.restaurer(zip, ouvrir: a.ouvrir);
      await restauree.close();
      final ecrits = await Directory(tmp.path)
          .list(recursive: true)
          .where((f) => f is File && p.basename(f.path).contains(RegExp(r'(piege|dehors)\.txt')))
          .map((f) => p.relative(f.path, from: tmp.path))
          .toList();
      // Le seul fichier écrit est la « photo » ramenée dans le dossier des photos.
      expect(ecrits, [p.join('a', 'documents', 'photos', 'piege.txt')]);
    });
  });
}
