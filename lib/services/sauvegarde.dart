import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../core/database.dart';

/// Ce que contient une sauvegarde (lu dans le fichier sauvegarde.json).
class InfoSauvegarde {
  const InfoSauvegarde({
    required this.date,
    required this.versionBase,
    required this.atelier,
    required this.clients,
    required this.commandes,
    required this.photos,
    required this.dossierPhotos,
  });

  final DateTime date;
  final int versionBase;
  final String atelier;
  final int clients;
  final int commandes;
  final int photos;

  /// Dossier des photos sur le téléphone d'origine : les chemins enregistrés
  /// dans la base commencent par lui, il faut les corriger à la restauration.
  final String dossierPhotos;

  factory InfoSauvegarde.fromJson(Map<String, Object?> j) => InfoSauvegarde(
        date: DateTime.parse(j['date'] as String),
        versionBase: j['version_base'] as int,
        atelier: (j['atelier'] as String?) ?? '',
        clients: (j['clients'] as int?) ?? 0,
        commandes: (j['commandes'] as int?) ?? 0,
        photos: (j['photos'] as int?) ?? 0,
        dossierPhotos: j['dossier_photos'] as String,
      );

  Map<String, Object?> toJson() => {
        'application': 'tail_pro',
        'date': date.toIso8601String(),
        'version_base': versionBase,
        'atelier': atelier,
        'clients': clients,
        'commandes': commandes,
        'photos': photos,
        'dossier_photos': dossierPhotos,
      };
}

/// Erreur compréhensible par l'utilisateur (affichée telle quelle).
class SauvegardeInvalide implements Exception {
  const SauvegardeInvalide(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Sauvegarde et restauration de toutes les données : un fichier .zip qui
/// contient la base (tail_pro.db), les photos (photos/…) et sauvegarde.json.
class Sauvegarde {
  Sauvegarde({
    required this.cheminBase,
    required this.dossierPhotos,
    required this.dossierTravail,
    required this.dossierSecours,
  });

  /// Fichier de la base en service.
  final String cheminBase;

  /// Dossier où l'appli range les photos (voir Photos).
  final String dossierPhotos;

  /// Dossier temporaire (fichiers .zip créés, extraction).
  final String dossierTravail;

  /// Dossier durable de l'appli : copie prise juste avant une restauration
  /// (pour pouvoir revenir en arrière) et date de la dernière sauvegarde.
  final String dossierSecours;

  /// Copie des données prise automatiquement avant la dernière restauration.
  String get copieAvantRestauration => p.join(dossierSecours, 'avant_restauration.zip');

  File get _marque => File(p.join(dossierSecours, 'derniere_sauvegarde.txt'));

  /// Date de la dernière sauvegarde envoyée hors de l'appli (null : jamais).
  Future<DateTime?> derniereSauvegarde() async {
    try {
      return DateTime.tryParse((await _marque.readAsString()).trim());
    } on FileSystemException {
      return null;
    }
  }

  Future<void> noterSauvegarde(DateTime d) async {
    await Directory(dossierSecours).create(recursive: true);
    await _marque.writeAsString(d.toIso8601String());
  }

  static const _fichierBase = 'tail_pro.db';
  static const _fichierInfo = 'sauvegarde.json';
  static const _prefixePhotos = 'photos/';

  /// Crée le fichier de sauvegarde. [db] reste ouverte et utilisable.
  /// [cible] : chemin du .zip ; par défaut un nom daté dans le dossier de travail.
  Future<File> creer(Database db, {String? cible, DateTime? maintenant}) async {
    final date = maintenant ?? DateTime.now();
    // Android écrit d'abord dans un journal (-wal) : tout reporter dans le
    // fichier principal avant de le copier.
    await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');

    final photos = await _photos();
    final info = InfoSauvegarde(
      date: date,
      versionBase: await db.getVersion(),
      atelier: (await db.query('parametres', columns: ['nom_atelier'])).firstOrNull?['nom_atelier']
              as String? ??
          '',
      clients: Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM clients')) ?? 0,
      commandes: Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM commandes')) ?? 0,
      photos: photos.length,
      dossierPhotos: dossierPhotos,
    );

    await Directory(dossierTravail).create(recursive: true);
    final zip = cible ?? p.join(dossierTravail, nomFichier(date));
    final encodeur = ZipFileEncoder()..create(zip);
    try {
      await encodeur.addFile(File(cheminBase), _fichierBase);
      for (final f in photos) {
        // Les photos sont déjà compressées (JPEG) : on les range telles quelles.
        await encodeur.addFile(f, '$_prefixePhotos${p.basename(f.path)}', 0);
      }
      final json = utf8.encode(const JsonEncoder.withIndent('  ').convert(info.toJson()));
      encodeur.addArchiveFile(ArchiveFile.bytes(_fichierInfo, json));
    } finally {
      await encodeur.close();
    }
    return File(zip);
  }

  /// « tail_pro_2026-12-05_0930.zip »
  static String nomFichier(DateTime d) {
    String deux(int n) => n.toString().padLeft(2, '0');
    return 'tail_pro_${d.year}-${deux(d.month)}-${deux(d.day)}_${deux(d.hour)}${deux(d.minute)}.zip';
  }

  /// Vérifie qu'un fichier est bien une sauvegarde Tail Pro utilisable par
  /// cette version de l'appli, et dit ce qu'elle contient.
  Future<InfoSauvegarde> lire(String zip) async {
    final entree = InputFileStream(zip);
    try {
      final Archive archive;
      try {
        archive = ZipDecoder().decodeStream(entree);
      } catch (_) {
        throw const SauvegardeInvalide('Ce fichier n\'est pas une sauvegarde Tail Pro.');
      }
      final infoFichier = archive.findFile(_fichierInfo);
      if (infoFichier == null || archive.findFile(_fichierBase) == null) {
        throw const SauvegardeInvalide('Ce fichier n\'est pas une sauvegarde Tail Pro.');
      }
      final InfoSauvegarde info;
      try {
        info = InfoSauvegarde.fromJson(
            jsonDecode(utf8.decode(infoFichier.readBytes()!)) as Map<String, Object?>);
      } catch (_) {
        throw const SauvegardeInvalide('Cette sauvegarde est abîmée : elle ne peut pas être lue.');
      }
      if (info.versionBase > AppDatabase.version) {
        throw const SauvegardeInvalide('Cette sauvegarde vient d\'une version plus récente de '
            'Tail Pro. Mettez l\'appli à jour avant de la restaurer.');
      }
      return info;
    } finally {
      await entree.close();
    }
  }

  /// Remplace toutes les données par celles de [zip]. La base doit être
  /// FERMÉE avant l'appel ; la nouvelle base est renvoyée ouverte.
  /// [ouvrir] ouvre la base (et applique les mises à jour si la sauvegarde
  /// vient d'une version plus ancienne de l'appli).
  Future<AppDatabase> restaurer(
    String zip, {
    required Future<AppDatabase> Function(String chemin) ouvrir,
  }) async {
    final info = await lire(zip);

    // 1. Tout extraire à côté, sans rien toucher aux données actuelles.
    final extraction = Directory(p.join(dossierTravail, 'restauration'));
    if (await extraction.exists()) await extraction.delete(recursive: true);
    final nouvellesPhotos = Directory(p.join(extraction.path, 'photos'));
    await nouvellesPhotos.create(recursive: true);
    final nouvelleBase = p.join(extraction.path, _fichierBase);

    final entree = InputFileStream(zip);
    try {
      final archive = ZipDecoder().decodeStream(entree);
      for (final f in archive.files) {
        if (!f.isFile) continue;
        // Seuls les fichiers attendus sont écrits, et jamais en dehors du
        // dossier d'extraction (un nom comme « ../x » est ramené à « x »).
        final String destination;
        if (f.name == _fichierBase) {
          destination = nouvelleBase;
        } else if (f.name.startsWith(_prefixePhotos) && p.basename(f.name).isNotEmpty) {
          destination = p.join(nouvellesPhotos.path, p.basename(f.name));
        } else {
          continue;
        }
        final sortie = OutputFileStream(destination);
        try {
          f.writeContent(sortie);
        } finally {
          await sortie.close();
        }
      }
    } finally {
      await entree.close();
    }
    if (!await File(nouvelleBase).exists()) {
      throw const SauvegardeInvalide('Cette sauvegarde est abîmée : la base est absente.');
    }

    // 2. Mettre la base en place (journaux de l'ancienne compris).
    for (final suffixe in ['', '-wal', '-shm', '-journal']) {
      final f = File('$cheminBase$suffixe');
      if (await f.exists()) await f.delete();
    }
    await Directory(p.dirname(cheminBase)).create(recursive: true);
    await File(nouvelleBase).copy(cheminBase);

    // 3. Les photos.
    final photos = Directory(dossierPhotos);
    if (await photos.exists()) await photos.delete(recursive: true);
    await photos.create(recursive: true);
    await for (final f in nouvellesPhotos.list()) {
      if (f is File) await f.copy(p.join(dossierPhotos, p.basename(f.path)));
    }
    await extraction.delete(recursive: true);

    // 4. Ouvrir, puis faire pointer les chemins des photos vers ce téléphone.
    final base = await ouvrir(cheminBase);
    await corrigerChemins(base.db, ancien: info.dossierPhotos, nouveau: dossierPhotos);
    return base;
  }

  /// Colonnes qui contiennent des chemins de photos (texte simple ou JSON).
  static const _colonnesPhotos = {
    'clients': ['photo'],
    'modeles': ['photos'],
    'commandes': ['photos_modele', 'tissus'],
    'parametres': ['logo'],
  };

  /// Remplace le dossier [ancien] par [nouveau] au début des chemins de photos.
  static Future<void> corrigerChemins(Database db,
      {required String ancien, required String nouveau}) async {
    if (ancien == nouveau) return;
    // Avec le séparateur final, « /photos » ne touche pas « /photos2/… ».
    // (« / » sur Android ; « \ » seulement si le chemin vient de Windows.)
    String dossier(String d) {
      if (d.endsWith('/') || d.endsWith(r'\')) return d;
      return d.contains('/') || !d.contains(r'\') ? '$d/' : '$d\\';
    }

    final de = dossier(ancien);
    final vers = dossier(nouveau);
    await db.transaction((txn) async {
      for (final e in _colonnesPhotos.entries) {
        for (final c in e.value) {
          await txn.rawUpdate(
            'UPDATE ${e.key} SET $c = REPLACE($c, ?, ?) WHERE $c LIKE ?',
            [de, vers, '%$de%'],
          );
        }
      }
    });
  }

  Future<List<File>> _photos() async {
    final d = Directory(dossierPhotos);
    if (!await d.exists()) return [];
    return [await for (final f in d.list()) if (f is File) f];
  }
}
