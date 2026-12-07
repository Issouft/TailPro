import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/database.dart';
import '../../core/format.dart';
import '../../providers.dart';
import '../../services/sauvegarde.dart';

/// Sauvegarde de toutes les données (base + photos) dans un fichier .zip à
/// envoyer hors du téléphone, et restauration depuis un tel fichier.
class SauvegardeScreen extends ConsumerStatefulWidget {
  const SauvegardeScreen({super.key});

  @override
  ConsumerState<SauvegardeScreen> createState() => _SauvegardeScreenState();
}

class _SauvegardeScreenState extends ConsumerState<SauvegardeScreen> {
  /// Texte affiché pendant une opération (null : rien en cours).
  String? _occupe;
  DateTime? _derniere;
  bool _copieDeSecours = false;

  @override
  void initState() {
    super.initState();
    _relireEtat();
  }

  Future<void> _relireEtat() async {
    final s = await ref.read(sauvegardeProvider.future);
    final derniere = await s.derniereSauvegarde();
    final secours = await File(s.copieAvantRestauration).exists();
    if (!mounted) return;
    setState(() {
      _derniere = derniere;
      _copieDeSecours = secours;
    });
  }

  void _message(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _sauvegarder() async {
    setState(() => _occupe = 'Préparation de la sauvegarde…');
    try {
      final s = await ref.read(sauvegardeProvider.future);
      final maintenant = DateTime.now();
      final zip = await s.creer(ref.read(databaseProvider).db, maintenant: maintenant);
      if (!mounted) return;
      setState(() => _occupe = null);
      final resultat = await SharePlus.instance.share(ShareParams(
        files: [XFile(zip.path, mimeType: 'application/zip')],
        subject: 'Sauvegarde Tail Pro du ${formatDateCourte(maintenant)}',
        text: 'Sauvegarde Tail Pro du ${formatDateCourte(maintenant)} à ${formatHeure(maintenant)}. '
            'À garder : elle permet de tout retrouver sur un autre téléphone.',
      ));
      if (resultat.status == ShareResultStatus.dismissed) {
        _message('Sauvegarde non envoyée.');
        return;
      }
      await s.noterSauvegarde(maintenant);
      await _relireEtat();
    } catch (e) {
      _message('La sauvegarde a échoué : $e');
    } finally {
      if (mounted) setState(() => _occupe = null);
    }
  }

  Future<void> _choisirEtRestaurer() async {
    final PlatformFile? fichier;
    try {
      fichier = await FilePicker.pickFile(dialogTitle: 'Choisir une sauvegarde Tail Pro');
    } catch (e) {
      _message('Impossible d\'ouvrir le sélecteur de fichiers : $e');
      return;
    }
    if (fichier?.path == null) return;
    await _restaurer(fichier!.path!, retourArriere: false);
  }

  Future<void> _annulerRestauration() async {
    final s = await ref.read(sauvegardeProvider.future);
    await _restaurer(s.copieAvantRestauration, retourArriere: true);
  }

  Future<void> _restaurer(String zip, {required bool retourArriere}) async {
    final s = await ref.read(sauvegardeProvider.future);
    final InfoSauvegarde info;
    try {
      info = await s.lire(zip);
    } on SauvegardeInvalide catch (e) {
      _message(e.message);
      return;
    } catch (e) {
      _message('Ce fichier ne peut pas être lu : $e');
      return;
    }
    if (!mounted) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.warning_amber),
        title: Text(retourArriere ? 'Revenir aux données d\'avant ?' : 'Restaurer cette sauvegarde ?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Du ${formatDate(info.date)} à ${formatHeure(info.date)}'),
            if (info.atelier.isNotEmpty) Text(info.atelier),
            const SizedBox(height: 8),
            Text('${info.clients} clients · ${info.commandes} commandes · ${info.photos} photos'),
            const SizedBox(height: 16),
            const Text(
              'Toutes les données actuelles de ce téléphone seront remplacées. '
              'Une copie en est gardée pour pouvoir revenir en arrière.',
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remplacer')),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _occupe = 'Restauration en cours…\nNe fermez pas l\'appli.');
    final actuelle = ref.read(databaseProvider);
    final remplacer = ref.read(remplacerBaseProvider);
    Future<AppDatabase> ouvrir(String chemin) => AppDatabase.open(path: chemin);

    // Copie des données actuelles, pour revenir en arrière. Un retour en
    // arrière part de cette copie : elle ne doit pas être écrasée.
    if (!retourArriere) {
      try {
        await s.creer(actuelle.db, cible: s.copieAvantRestauration);
      } catch (e) {
        if (mounted) setState(() => _occupe = null);
        _message('Restauration annulée : impossible de mettre les données actuelles de côté ($e).');
        return;
      }
    }

    await actuelle.close();
    AppDatabase nouvelle;
    String? erreur;
    try {
      nouvelle = await s.restaurer(zip, ouvrir: ouvrir);
    } catch (e) {
      erreur = '$e';
      // Remettre les données d'avant.
      try {
        nouvelle = await s.restaurer(s.copieAvantRestauration, ouvrir: ouvrir);
      } catch (_) {
        nouvelle = await ouvrir(s.cheminBase);
      }
    }
    if (erreur != null) {
      if (mounted) setState(() => _occupe = null);
      _message('La restauration a échoué, les données d\'avant ont été remises : $erreur');
    }
    // Toute l'appli repart avec la nouvelle base (retour à l'accueil).
    remplacer(nouvelle);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final jours = _derniere == null ? null : jour(DateTime.now()).difference(jour(_derniere!)).inDays;
    final aFaire = jours == null || jours >= 7;

    return PopScope(
      canPop: _occupe == null,
      child: Scaffold(
        appBar: AppBar(title: const Text('Sauvegarde')),
        body: Stack(
          children: [
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  color: aFaire ? theme.colorScheme.errorContainer : null,
                  child: ListTile(
                    leading: Icon(aFaire ? Icons.warning_amber : Icons.verified_outlined, size: 32),
                    title: Text(_derniere == null
                        ? 'Aucune sauvegarde envoyée'
                        : 'Dernière sauvegarde : ${formatJourRelatif(_derniere!).toLowerCase()}'),
                    subtitle: Text(aFaire
                        ? 'Faites une sauvegarde au moins une fois par semaine.'
                        : 'Le ${formatDate(_derniere!)} à ${formatHeure(_derniere!)}'),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'La sauvegarde contient tous les clients, mesures, commandes, modèles, '
                  'rendez-vous, paramètres et photos. Envoyez-la hors du téléphone '
                  '(Google Drive, WhatsApp, e-mail…) : en cas de perte ou de panne, '
                  'tout pourra être remis sur un autre téléphone.',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _occupe == null ? _sauvegarder : null,
                  icon: const Icon(Icons.backup_outlined),
                  label: const Text('Créer et envoyer une sauvegarde'),
                ),
                const SizedBox(height: 32),
                Text('Restaurer', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                Text(
                  'Remplace toutes les données de ce téléphone par celles d\'une sauvegarde '
                  '(fichier « tail_pro_….zip »). Téléchargez-la d\'abord si elle est sur Drive ou WhatsApp.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _occupe == null ? _choisirEtRestaurer : null,
                  icon: const Icon(Icons.settings_backup_restore),
                  label: const Text('Restaurer une sauvegarde'),
                ),
                if (_copieDeSecours) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: _occupe == null ? _annulerRestauration : null,
                    icon: const Icon(Icons.undo),
                    label: const Text('Revenir aux données d\'avant la dernière restauration'),
                  ),
                ],
              ],
            ),
            if (_occupe != null)
              ColoredBox(
                color: Colors.black45,
                child: Center(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(),
                          const SizedBox(height: 16),
                          Text(_occupe!, textAlign: TextAlign.center),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
