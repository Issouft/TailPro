import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/format.dart';
import '../../core/icons/app_icons.dart';
import '../../models/commande.dart';
import '../../models/paiement.dart';
import '../../providers.dart';
import '../../services/documents_pdf.dart';
import '../../services/photos.dart';
import '../../services/recu.dart';
import '../clients/client_detail_screen.dart';
import '../mesures/tableau_mesures.dart';
import '../modeles/modele_form_screen.dart';
import 'commande_form_screen.dart';
import 'encaissement_dialog.dart';
import 'scanner_qr_screen.dart';

class CommandeDetailScreen extends ConsumerWidget {
  const CommandeDetailScreen({super.key, required this.commandeId});

  final int commandeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final commande = ref.watch(commandeProvider(commandeId));
    return commande.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: Center(child: Text('Erreur : $e'))),
      data: (c) => c == null
          ? const Scaffold(body: Center(child: Text('Commande introuvable')))
          : _Fiche(commande: c),
    );
  }
}

class _Fiche extends ConsumerWidget {
  const _Fiche({required this.commande});

  final Commande commande;

  Future<void> _changerStatut(BuildContext context, WidgetRef ref, StatutCommande statut) async {
    final repo = ref.read(commandeRepositoryProvider);
    // Livraison avec un reste à payer : proposer d'encaisser le solde
    // (l'argent est l'affaire de l'administrateur).
    if (statut == StatutCommande.livree && commande.reste > 0 && ref.read(peutEncaisserProvider)) {
      final choix = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Reste à payer'),
          content: Text('Le client doit encore ${formatFcfa(commande.reste)}.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
            TextButton(onPressed: () => Navigator.pop(ctx, 'credit'), child: const Text('Livrer sans payer')),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'solde'), child: const Text('Encaisser')),
          ],
        ),
      );
      if (choix == null || !context.mounted) return;
      // Paiement abandonné : la commande n'est pas livrée non plus.
      if (choix == 'solde' && !await _encaisser(context, ref)) return;
    }
    await repo.changerStatut(commande.id!, statut);
    rafraichirCommandes(ref);
  }

  /// Renvoie vrai si un paiement a été enregistré.
  Future<bool> _encaisser(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(commandeRepositoryProvider);
    final par = ref.read(sessionProvider)?.nom ?? '';
    final e = await saisirEncaissement(context, reste: commande.reste);
    if (e == null) return false;
    await repo.encaisser(Paiement(
      commandeId: commande.id!,
      montant: e.montant,
      date: e.date,
      moyen: e.moyen,
      encaissePar: par,
    ));
    rafraichirCommandes(ref);
    return true;
  }

  Future<void> _supprimerPaiement(BuildContext context, WidgetRef ref, Paiement p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer ce paiement ?'),
        content: Text('${formatFcfa(p.montant)} seront de nouveau à payer par le client.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Garder')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(commandeRepositoryProvider).supprimerPaiement(p.id!);
    rafraichirCommandes(ref);
  }

  Future<void> _envoyerRecu(BuildContext context, WidgetRef ref, List<Paiement> paiements) async {
    final atelier = await ref.read(parametresProvider.future);
    if (!context.mounted) return;
    await _ouvrirWhatsapp(context, texteRecu(commande, paiements, atelier));
  }

  Future<void> _whatsapp(BuildContext context, {required bool avecMontant}) async {
    final texte = commande.statut == StatutCommande.prete
        ? 'Bonjour ${commande.clientNom}, votre commande est prête. '
            '${avecMontant && commande.reste > 0 ? 'Reste à payer : ${formatFcfa(commande.reste)}. ' : ''}'
            'À bientôt !'
        : 'Bonjour ${commande.clientNom}, votre commande sera prête le '
            '${formatDate(commande.dateRdv)}.';
    await _ouvrirWhatsapp(context, texte);
  }

  /// Ouvre la conversation du client avec ce message, prêt à envoyer.
  Future<void> _ouvrirWhatsapp(BuildContext context, String texte) async {
    final uri = Uri.parse('https://wa.me/${telephoneInternational(commande.clientTelephone)}'
        '?text=${Uri.encodeComponent(texte)}');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Impossible d\'ouvrir WhatsApp')));
    }
  }

  Future<void> _recu(BuildContext context, WidgetRef ref, {required bool avecMontants}) async {
    final choix = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(AppIcons.pdf),
              title: const Text('Partager le reçu PDF'),
              subtitle: const Text('WhatsApp, Drive, e-mail…'),
              onTap: () => Navigator.pop(ctx, 'pdf'),
            ),
            ListTile(
              leading: const Icon(AppIcons.print),
              title: const Text('Imprimer / Aperçu PDF'),
              onTap: () => Navigator.pop(ctx, 'imprimer'),
            ),
            ListTile(
              leading: const Icon(AppIcons.csv),
              title: const Text('Partager en texte'),
              subtitle: const Text('Envoi rapide sans pièce jointe'),
              onTap: () => Navigator.pop(ctx, 'texte'),
            ),
          ],
        ),
      ),
    );
    if (choix == null || !context.mounted) return;
    try {
      final parametres = await ref.read(parametresRepositoryProvider).lire();
      if (choix == 'texte') {
        final texte = DocumentsPdf.texteRecuCommande(
          commande,
          parametres,
          afficherMontants: avecMontants,
        );
        await DocumentsPdf.partagerTexte(
          texte: texte,
          sujet: 'Bon de commande n° ${commande.id} · ${parametres.nomAtelier}',
        );
        return;
      }
      final bytes = await DocumentsPdf.genererRecuCommande(
        commande: commande,
        parametres: parametres,
        afficherMontants: avecMontants,
      );
      final nom = 'commande_${commande.id ?? 'nouvelle'}.pdf';
      if (choix == 'imprimer') {
        await DocumentsPdf.imprimerPdf(bytes: bytes, nomDocument: nom);
      } else {
        await DocumentsPdf.partagerPdf(
          bytes: bytes,
          nomFichier: nom,
          sujet: 'Bon de commande n° ${commande.id} · ${parametres.nomAtelier}',
          texte: 'Bon de commande n° ${commande.id} pour ${commande.clientNom}.',
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Impossible de générer le reçu : $e')));
      }
    }
  }

  Future<void> _choisirStatut(BuildContext context, WidgetRef ref) async {
    final choisi = await showModalBottomSheet<StatutCommande>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Corriger le statut de la commande',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
              ),
            ),
            for (final s in StatutCommande.values)
              ListTile(
                leading: Icon(switch (s) {
                  StatutCommande.enCours => Icons.content_cut,
                  StatutCommande.prete => Icons.check_circle_outline,
                  StatutCommande.livree => Icons.done_all,
                  StatutCommande.annulee => Icons.block,
                }),
                title: Text(s.libelle),
                trailing: s == commande.statut
                    ? Icon(Icons.check, color: Theme.of(ctx).colorScheme.primary)
                    : null,
                onTap: () => Navigator.pop(ctx, s),
              ),
          ],
        ),
      ),
    );
    if (choisi == null || choisi == commande.statut || !context.mounted) return;
    await _appliquerChangementStatut(context, ref, choisi);
  }

  Future<void> _appliquerChangementStatut(
    BuildContext context,
    WidgetRef ref,
    StatutCommande cible,
  ) async {
    if (cible == commande.statut) return;
    // Confirmation si retour en arrière ou annulation/reprise.
    final estAvanceNormale = commande.statut.suivant == cible;
    if (!estAvanceNormale) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Changer le statut ?'),
          content: Text(
            'Passer cette commande de « ${commande.statut.libelle} » à « ${cible.libelle} » ?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirmer')),
          ],
        ),
      );
      if (ok != true || !context.mounted) return;
    }
    await _changerStatut(context, ref, cible);
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Statut mis à jour : ${cible.libelle}')));
    }
  }

  Future<void> _menu(BuildContext context, WidgetRef ref, String action) async {
    final repo = ref.read(commandeRepositoryProvider);
    switch (action) {
      case 'modifier':
        final client = await ref.read(clientRepositoryProvider).parId(commande.clientId);
        if (client == null || !context.mounted) return;
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => CommandeFormScreen(client: client, commande: commande)),
        );
      case 'changer_statut':
        await _choisirStatut(context, ref);
      case 'annuler':
        await repo.changerStatut(commande.id!, StatutCommande.annulee);
        rafraichirCommandes(ref);
      case 'reprendre':
        await repo.changerStatut(commande.id!, StatutCommande.enCours);
        rafraichirCommandes(ref);
      case 'supprimer':
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Supprimer cette commande ?'),
            content: const Text('Cette action est définitive. Pour garder une trace, '
                'préférez « Annuler la commande ».'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Garder')),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Supprimer'),
              ),
            ],
          ),
        );
        if (ok != true) return;
        await repo.supprimer(commande.id!);
        for (final p in commande.toutesLesPhotos) {
          await Photos.supprimer(p);
        }
        rafraichirCommandes(ref);
        if (context.mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = commande;
    final prises = ref.watch(historiqueMesuresProvider(c.clientId));
    final prise = prises.value?.where((p) => p.id == c.priseId).firstOrNull;
    final retard = c.enRetard(DateTime.now());
    final suivant = c.statut.suivant;
    final voirFinances = ref.watch(peutVoirFinancesProvider);
    final peutEncaisser = ref.watch(peutEncaisserProvider);
    final peutSupprimer = ref.watch(peutSupprimerProvider);
    final paiements = voirFinances
        ? ref.watch(paiementsProvider(c.id!)).value ?? const <Paiement>[]
        : const <Paiement>[];

    return Scaffold(
      appBar: AppBar(
        title: Text('Commande n° ${c.id}'),
        actions: [
          if (c.id != null)
            IconButton(
              tooltip: 'Étiquette QR',
              icon: const Icon(Icons.qr_code_2),
              onPressed: () => afficherEtiquetteQr(context, ref, c),
            ),
          PopupMenuButton<String>(
            onSelected: (a) => _menu(context, ref, a),
            itemBuilder: (_) => [
              if (!c.statut.termine) const PopupMenuItem(value: 'modifier', child: Text('Modifier')),
              const PopupMenuItem(value: 'changer_statut', child: Text('Changer le statut')),
              if (!c.statut.termine)
                const PopupMenuItem(value: 'annuler', child: Text('Annuler la commande')),
              if (c.statut == StatutCommande.annulee)
                const PopupMenuItem(value: 'reprendre', child: Text('Reprendre la commande')),
              if (peutSupprimer) const PopupMenuItem(value: 'supprimer', child: Text('Supprimer')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(AppIcons.person, size: 28),
              title: Text(c.clientNom),
              subtitle: c.clientTelephone.isEmpty ? null : Text(c.clientTelephone),
              trailing: const Icon(AppIcons.arrowNext, size: 18),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => ClientDetailScreen(clientId: c.clientId)),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Étapes (cliquables pour corriger un changement par erreur)
          _Etapes(
            statut: c.statut,
            onChoisir: (s) => _appliquerChangementStatut(context, ref, s),
          ),
          if (suivant != null) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => _changerStatut(context, ref, suivant),
              icon: Icon(switch (suivant) {
                StatutCommande.prete => AppIcons.ready,
                _ => AppIcons.delivered,
              }),
              label: Text(switch (suivant) {
                StatutCommande.prete => 'Marquer comme prête',
                _ => 'Marquer comme livrée',
              }),
            ),
          ],
          if (c.clientTelephone.isNotEmpty && !c.statut.termine) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _whatsapp(context, avecMontant: voirFinances),
              icon: const Icon(AppIcons.whatsapp),
              label: Text(c.statut == StatutCommande.prete
                  ? 'Prévenir le client (WhatsApp)'
                  : 'Rappeler la date au client (WhatsApp)'),
            ),
          ],
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _recu(context, ref, avecMontants: voirFinances),
            icon: const Icon(AppIcons.receipt),
            label: const Text('Reçu / Bon de commande'),
          ),
          const SizedBox(height: 16),

          // Livraison
          Card(
            color: retard ? theme.colorScheme.errorContainer : null,
            child: ListTile(
              leading: Icon(retard ? AppIcons.warning : AppIcons.calendar, size: 28),
              title: Text(formatDate(c.dateRdv), style: theme.textTheme.titleMedium),
              subtitle: Text([
                if (retard) 'En retard',
                c.dateRdvManuelle ? 'Date choisie à la main' : 'Date conseillée',
                'Commandée le ${formatDateCourte(c.dateCommande)}',
              ].join(' · ')),
            ),
          ),
          const SizedBox(height: 12),

          // Paiement (selon permissions finances / encaissement)
          if (voirFinances) Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Ligne('Prix total', formatFcfa(c.prixTotal)),
                  _Ligne('Déjà versé', formatFcfa(c.avance)),
                  const Divider(),
                  _Ligne(
                    'Reste à payer',
                    formatFcfa(c.reste < 0 ? 0 : c.reste),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: c.reste > 0 ? theme.colorScheme.error : null,
                    ),
                  ),
                  if (c.reste > 0 && peutEncaisser) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => _encaisser(context, ref),
                      icon: const Icon(AppIcons.payments),
                      label: const Text('Encaisser un paiement'),
                    ),
                  ],
                  if (paiements.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text('Paiements reçus', style: theme.textTheme.titleSmall),
                    for (final p in paiements)
                      ListTile(
                        key: ValueKey('paiement-${p.id}'),
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(formatFcfa(p.montant), style: theme.textTheme.bodyLarge),
                        subtitle: Text(p.moyen == MoyenPaiement.reprise
                            ? 'Total versé avant l\'historique des paiements'
                            : [
                                formatDateCourte(p.date),
                                p.moyen.libelle,
                                if (p.encaissePar.isNotEmpty) 'reçu par ${p.encaissePar}',
                              ].join(' · ')),
                        trailing: peutEncaisser && peutSupprimer
                            ? IconButton(
                                tooltip: 'Supprimer ce paiement',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => _supprimerPaiement(context, ref, p),
                              )
                            : null,
                      ),
                    const SizedBox(height: 8),
                    if (c.clientTelephone.isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: () => _envoyerRecu(context, ref, paiements),
                        icon: const Icon(Icons.receipt_long_outlined),
                        label: const Text('Envoyer le reçu (WhatsApp)'),
                      )
                    else
                      Text(
                        'Pour envoyer un reçu, ajoutez le téléphone du client sur sa fiche.',
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ],
              ),
            ),
          ),
          if (voirFinances) const SizedBox(height: 16),

          // Ouvrage
          Text('Ouvrage', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          _Ligne('Modèles', c.modelesNoms.isNotEmpty
              ? c.modelesNoms
              : (c.photosModele.isNotEmpty ? 'Voir la photo' : '—')),
          if (c.photosModele.isNotEmpty) ...[
            const SizedBox(height: 8),
            ApercuPhotos(photos: c.photosModele, taille: 160),
            const SizedBox(height: 8),
            // Modèle photographié qui n'est pas encore au catalogue.
            if (c.modeleIds.isEmpty) ...[
              OutlinedButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => ModeleFormScreen(depuisCommande: c)),
                ),
                icon: const Icon(Icons.library_add_outlined),
                label: const Text('Ajouter ce modèle au catalogue'),
              ),
              const SizedBox(height: 8),
            ],
          ],
          _Ligne('Quantité', '${c.quantite}'),
          if (c.tissus.isEmpty) _Ligne('Tissu', 'Non précisé'),
          for (final (i, t) in c.tissus.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: GestureDetector(
                onTap: t.photo == null ? null : () => voirPhoto(context, t.photo!),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: PhotoLocale(t.photo, taille: 56, icone: AppIcons.fabric),
                ),
              ),
              title: Text([
                c.tissus.length > 1 ? 'Tissu ${i + 1}' : 'Tissu',
                if (t.description.isNotEmpty) t.description,
              ].join(' · ')),
              subtitle: Text(t.libelleSource),
            ),
          if (c.note.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(c.note),
          ],
          const SizedBox(height: 16),

          // Mesures
          Text('Mesures', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (prise != null)
            Card(
              child: Padding(padding: const EdgeInsets.all(12), child: TableauMesures(prise: prise)),
            )
          else
            const Text('Aucune prise de mesures liée à cette commande.'),
        ],
      ),
    );
  }
}

class _Ligne extends StatelessWidget {
  const _Ligne(this.libelle, this.valeur, {this.style});

  final String libelle;
  final String valeur;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(libelle, style: style)),
            const SizedBox(width: 12),
            Flexible(child: Text(valeur, style: style, textAlign: TextAlign.end)),
          ],
        ),
      );
}

/// Frise des étapes : en couture → prête → livrée (cliquable pour corriger).
class _Etapes extends StatelessWidget {
  const _Etapes({required this.statut, required this.onChoisir});

  final StatutCommande statut;
  final ValueChanged<StatutCommande> onChoisir;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (statut == StatutCommande.annulee) {
      return ActionChip(
        avatar: const Icon(Icons.block),
        label: const Text('Commande annulée · Appuyer pour reprendre'),
        backgroundColor: theme.colorScheme.errorContainer,
        onPressed: () => onChoisir(StatutCommande.enCours),
      );
    }
    const etapes = [
      StatutCommande.enCours,
      StatutCommande.prete,
      StatutCommande.livree,
    ];
    final atteinte = etapes.indexOf(statut);
    return Row(
      children: [
        for (var i = 0; i < etapes.length; i++)
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: etapes[i] == statut ? null : () => onChoisir(etapes[i]),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    Icon(
                      i <= atteinte ? Icons.check_circle : Icons.radio_button_unchecked,
                      color: i <= atteinte ? theme.colorScheme.primary : theme.colorScheme.outline,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      etapes[i].libelle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: i == atteinte ? FontWeight.bold : null,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
