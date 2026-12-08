import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Photos (modèles, tissus, clients) copiées dans le dossier de l'application,
/// pour qu'elles restent disponibles même si la galerie est vidée.
class Photos {
  static final _picker = ImagePicker();

  /// Demande « appareil photo » ou « galerie », puis enregistre la photo.
  /// Renvoie son chemin, ou null si l'utilisateur annule.
  static Future<String?> choisir(BuildContext context) async {
    final camera = _picker.supportsImageSource(ImageSource.camera);
    final source = camera
        ? await showModalBottomSheet<ImageSource>(
            context: context,
            builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    leading: const Icon(Icons.photo_camera),
                    title: const Text('Prendre une photo'),
                    onTap: () => Navigator.pop(ctx, ImageSource.camera),
                  ),
                  ListTile(
                    leading: const Icon(Icons.photo_library),
                    title: const Text('Choisir dans la galerie'),
                    onTap: () => Navigator.pop(ctx, ImageSource.gallery),
                  ),
                ],
              ),
            ),
          )
        : ImageSource.gallery;
    if (source == null) return null;

    final XFile? image;
    try {
      image = await _picker.pickImage(source: source, maxWidth: 1600, imageQuality: 75);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Impossible d\'ouvrir l\'appareil photo ou la galerie')),
        );
      }
      return null;
    }
    if (image == null) return null;
    return _copierDansDossier(image.path);
  }

  /// Copie indépendante d'une photo déjà enregistrée (par exemple d'une commande
  /// vers le catalogue), pour que supprimer l'une n'efface pas l'autre.
  /// Renvoie null si le fichier d'origine a disparu.
  static Future<String?> copier(String chemin) async {
    if (!await File(chemin).exists()) return null;
    return _copierDansDossier(chemin);
  }

  static int _dernier = 0;

  static Future<String> _copierDansDossier(String source) async {
    final dossier = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'photos'));
    await dossier.create(recursive: true);
    final extension = p.extension(source).isEmpty ? '.jpg' : p.extension(source);
    // Nom unique, même pour plusieurs copies dans la même microseconde.
    var n = DateTime.now().microsecondsSinceEpoch;
    if (n <= _dernier) n = _dernier + 1;
    _dernier = n;
    final cible = p.join(dossier.path, '$n$extension');
    await File(source).copy(cible);
    return cible;
  }

  /// Supprime le fichier d'une photo qui n'est plus utilisée.
  static Future<void> supprimer(String? chemin) async {
    if (chemin == null) return;
    try {
      await File(chemin).delete();
    } catch (_) {
      // Fichier déjà absent : rien à faire.
    }
  }
}

/// Affiche une photo locale, avec une icône si le fichier manque.
class PhotoLocale extends StatelessWidget {
  const PhotoLocale(this.chemin,
      {super.key, this.taille, this.icone = Icons.image_outlined, this.fit = BoxFit.cover});

  final String? chemin;
  final double? taille;
  final IconData icone;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final vide = Container(
      width: taille,
      height: taille,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Icon(icone, color: Theme.of(context).colorScheme.outline),
    );
    if (chemin == null) return vide;
    return Image.file(
      File(chemin!),
      width: taille,
      height: taille,
      fit: fit,
      errorBuilder: (_, _, _) => vide,
    );
  }
}

/// Rangée de photos modifiable : toucher pour agrandir, croix pour retirer,
/// bouton final pour prendre une photo ou l'importer de la galerie.
class GaleriePhotos extends StatelessWidget {
  const GaleriePhotos({
    super.key,
    required this.photos,
    required this.onAjout,
    required this.onRetrait,
    this.libelleAjout = 'Photo',
    this.taille = 120,
  });

  final List<String> photos;
  final ValueChanged<String> onAjout;
  final ValueChanged<String> onRetrait;
  final String libelleAjout;
  final double taille;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: taille,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final p in photos)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Stack(
                children: [
                  GestureDetector(
                    onTap: () => voirPhoto(context, p),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: PhotoLocale(p, taille: taille),
                    ),
                  ),
                  Positioned(
                    top: 4,
                    right: 4,
                    child: IconButton.filledTonal(
                      tooltip: 'Retirer la photo',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => onRetrait(p),
                    ),
                  ),
                ],
              ),
            ),
          SizedBox(
            width: taille,
            child: OutlinedButton(
              onPressed: () async {
                final chemin = await Photos.choisir(context);
                if (chemin != null) onAjout(chemin);
              },
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.all(8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              // Réduit le contenu si la case est petite, plutôt que de déborder.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.add_a_photo, size: 32),
                    const SizedBox(height: 8),
                    Text(libelleAjout, textAlign: TextAlign.center),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Rangée de photos en lecture seule (toucher pour agrandir).
class ApercuPhotos extends StatelessWidget {
  const ApercuPhotos({super.key, required this.photos, this.taille = 120});

  final List<String> photos;
  final double taille;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: taille,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final p in photos)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: GestureDetector(
                  onTap: () => voirPhoto(context, p),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: PhotoLocale(p, taille: taille),
                  ),
                ),
              ),
          ],
        ),
      );
}

/// Ouvre une photo en plein écran.
void voirPhoto(BuildContext context, String chemin) => Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
          body: Center(child: InteractiveViewer(child: PhotoLocale(chemin))),
        ),
      ),
    );

/// Avatar d'un client : sa photo si elle existe, sinon ses initiales.
class AvatarClient extends StatelessWidget {
  const AvatarClient({super.key, required this.initiales, this.photo, this.rayon = 20});

  final String initiales;
  final String? photo;
  final double rayon;

  @override
  Widget build(BuildContext context) {
    final existe = photo != null && File(photo!).existsSync();
    return CircleAvatar(
      radius: rayon,
      backgroundImage: existe ? FileImage(File(photo!)) : null,
      child: existe ? null : Text(initiales, style: TextStyle(fontSize: rayon * 0.7)),
    );
  }
}
