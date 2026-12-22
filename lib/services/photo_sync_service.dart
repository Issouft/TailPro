import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Contrat de stockage cloud pour les photos de l'atelier (Firebase Storage en production).
abstract class PhotoStorageBackend {
  Future<String> envoyerPhoto({
    required String atelierId,
    required String cheminLocal,
  });

  Future<void> telechargerPhoto({
    required String storagePath,
    required String cheminLocalCible,
  });
}

/// Suivi et file d'attente de synchronisation des photos locales (`photos_sync`).
class PhotoSyncService {
  PhotoSyncService({required Database db, PhotoStorageBackend? backend})
      : this._(db, backend);

  PhotoSyncService._(this._db, this._backend);

  final Database _db;
  final PhotoStorageBackend? _backend;

  /// Enregistre une photo locale dans la file d'envoi vers le cloud.
  Future<void> marquerAEnvoyer(String cheminLocal) async {
    if (cheminLocal.isEmpty) return;
    await _db.insert(
      'photos_sync',
      {
        'chemin_local': cheminLocal,
        'etat': 'en_attente_envoi',
        'maj': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  /// Synchronise les photos en attente d'envoi si un backend est configuré.
  Future<int> envoyerEnAttente(String atelierId) async {
    final backend = _backend;
    if (backend == null) return 0;
    final rows = await _db.query(
      'photos_sync',
      where: "etat = 'en_attente_envoi'",
    );
    var envoyees = 0;
    for (final r in rows) {
      final chemin = r['chemin_local'] as String;
      if (!await File(chemin).exists()) continue;
      final storagePath = await backend.envoyerPhoto(
        atelierId: atelierId,
        cheminLocal: chemin,
      );
      await _db.update(
        'photos_sync',
        {
          'storage_path': storagePath,
          'etat': 'synchronisee',
          'maj': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'chemin_local = ?',
        whereArgs: [chemin],
      );
      envoyees++;
    }
    return envoyees;
  }

  /// Construit un chemin distant déterministe sous `ateliers/{atelierId}/photos/{nom}`.
  static String cheminDistant(String atelierId, String cheminLocal) =>
      'ateliers/$atelierId/photos/${p.basename(cheminLocal)}';
}
