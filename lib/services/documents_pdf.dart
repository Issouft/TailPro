import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../core/format.dart';
import '../models/client.dart';
import '../models/commande.dart';
import '../models/mesure.dart';
import '../models/paiement.dart';
import '../models/parametres.dart';
import 'finances.dart';
import 'qr_commande.dart';

/// Génération et partage de documents de l'atelier (reçus de commande,
/// fiches de mesures, bilans financiers) en PDF ou en texte.
abstract final class DocumentsPdf {
  static final _bleu = PdfColor.fromHex('#1565C0');
  static final _bleuClair = PdfColor.fromHex('#E3F2FD');
  static final _grisFond = PdfColor.fromHex('#F5F7FA');
  static final _grisBord = PdfColor.fromHex('#CFD8DC');
  static final _rouge = PdfColor.fromHex('#C62828');

  /// Nettoie les caractères non pris en charge par la police Helvetica PDF
  /// (notamment l'espace fine insécable \u202F générée par NumberFormat('fr')).
  static String nettoyer(String texte) => texte
      .replaceAll('\u202F', ' ')
      .replaceAll('\u00A0', ' ')
      .replaceAll('’', "'")
      .replaceAll('‘', "'")
      .replaceAll('«', '"')
      .replaceAll('»', '"')
      .replaceAll('—', '-')
      .replaceAll('–', '-')
      .replaceAll('œ', 'oe')
      .replaceAll('Œ', 'OE')
      .replaceAll('…', '...');

  /// Nombre de paiements détaillés sur le reçu (page A5 unique) ; au-delà, les
  /// plus anciens sont regroupés sur une ligne.
  static const paiementsDetailles = 8;

  /// Libellé d'un paiement sur le reçu : date et moyen.
  static String libellePaiement(Paiement p) => p.moyen == MoyenPaiement.reprise
      ? 'Versé avant l\'historique'
      : '${formatDateCourte(p.date)} · ${p.moyen.libelle}';

  /// Paiements à détailler, les plus anciens regroupés au-delà de [paiementsDetailles].
  static List<(String, int)> _lignesPaiements(List<Paiement> paiements) {
    if (paiements.length <= paiementsDetailles) {
      return [for (final p in paiements) (libellePaiement(p), p.montant)];
    }
    final regroupes = paiements.length - paiementsDetailles + 1;
    return [
      (
        '$regroupes premiers paiements',
        paiements.take(regroupes).fold(0, (s, p) => s + p.montant),
      ),
      for (final p in paiements.skip(regroupes)) (libellePaiement(p), p.montant),
    ];
  }

  /// Reçu texte prêt à être envoyé par WhatsApp ou SMS. Avec [paiements], le
  /// détail des versements figure sous le prix total.
  static String texteRecuCommande(
    Commande commande,
    Parametres parametres, {
    required bool afficherMontants,
    List<Paiement> paiements = const [],
  }) {
    final buf = StringBuffer()
      ..writeln('=== ${parametres.nomAtelier.toUpperCase()} ===');
    if (parametres.telephone.isNotEmpty) {
      buf.writeln('Tél : ${parametres.telephone}');
    }
    buf
      ..writeln('--------------------------------')
      ..writeln('BON DE COMMANDE N° ${commande.id ?? '-'}')
      ..writeln('Date : ${formatDateCourte(commande.dateCommande)}')
      ..writeln('Statut : ${commande.statut.libelle}')
      ..writeln('Livraison prévue : ${formatDate(commande.dateRdv)}')
      ..writeln('--------------------------------')
      ..writeln('Client : ${commande.clientNom}');
    if (commande.clientTelephone.isNotEmpty) {
      buf.writeln('Tél client : ${commande.clientTelephone}');
    }
    final ouvrage = commande.modelesNoms.isNotEmpty
        ? commande.modelesNoms
        : (commande.photosModele.isNotEmpty ? 'Modèle en photo' : 'Sur mesure');
    buf.writeln('Ouvrage : $ouvrage (x${commande.quantite})');
    if (commande.tissus.isNotEmpty) {
      final tissus = commande.tissus
          .map((t) => t.description.isEmpty ? t.libelleSource : '${t.description} (${t.libelleSource})')
          .join(', ');
      buf.writeln('Tissu(s) : $tissus');
    }
    if (afficherMontants) {
      buf
        ..writeln('--------------------------------')
        ..writeln('Prix total : ${formatFcfa(commande.prixTotal)}');
      if (paiements.isNotEmpty) buf.writeln('Paiements reçus :');
      for (final (libelle, montant) in _lignesPaiements(paiements)) {
        buf.writeln('- $libelle : ${formatFcfa(montant)}');
      }
      buf
        ..writeln('Déjà versé : ${formatFcfa(commande.avance)}')
        ..writeln('Reste à payer : ${formatFcfa(commande.reste < 0 ? 0 : commande.reste)}');
    }
    if (commande.note.isNotEmpty) {
      buf
        ..writeln('--------------------------------')
        ..writeln('Note : ${commande.note}');
    }
    buf
      ..writeln('================================')
      ..writeln('Merci pour votre confiance !');
    return buf.toString();
  }

  /// Génère le PDF du bon de commande / reçu client, avec le détail des
  /// [paiements] quand les montants sont affichés.
  static Future<Uint8List> genererRecuCommande({
    required Commande commande,
    required Parametres parametres,
    required bool afficherMontants,
    List<Paiement> paiements = const [],
  }) async {
    final pdf = pw.Document();
    final logo = await _chargerLogo(parametres.logo);
    final ouvrage = commande.modelesNoms.isNotEmpty
        ? commande.modelesNoms
        : (commande.photosModele.isNotEmpty ? 'Modèle en photo' : 'Confection sur mesure');

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a5,
        margin: const pw.EdgeInsets.all(24),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            _entete(
              titre: 'BON DE COMMANDE',
              sousTitre: 'N° ${commande.id ?? '-'} · ${formatDateCourte(commande.dateCommande)}',
              parametres: parametres,
              logo: logo,
            ),
            pw.SizedBox(height: 14),
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: _grisFond,
                borderRadius: pw.BorderRadius.circular(6),
                border: pw.Border.all(color: _grisBord),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  _ligneInfo('Client', commande.clientNom, gras: true),
                  if (commande.clientTelephone.isNotEmpty)
                    _ligneInfo('Téléphone', commande.clientTelephone),
                  _ligneInfo('Livraison prévue', formatDate(commande.dateRdv), gras: true),
                  _ligneInfo('Statut', commande.statut.libelle),
                ],
              ),
            ),
            pw.SizedBox(height: 12),
            pw.Text(
              nettoyer('DÉTAILS DE L\'OUVRAGE'),
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: _bleu),
            ),
            pw.SizedBox(height: 6),
            _ligneInfo('Modèle(s)', ouvrage),
            _ligneInfo('Quantité', '${commande.quantite} pièce(s)'),
            if (commande.tissus.isNotEmpty) ...[
              pw.SizedBox(height: 4),
              for (final (i, t) in commande.tissus.indexed)
                _ligneInfo(
                  commande.tissus.length > 1 ? 'Tissu ${i + 1}' : 'Tissu',
                  [if (t.description.isNotEmpty) t.description, t.libelleSource].join(' · '),
                ),
            ],
            if (commande.note.isNotEmpty) ...[
              pw.SizedBox(height: 4),
              _ligneInfo('Note', commande.note),
            ],
            if (afficherMontants) ...[
              pw.SizedBox(height: 14),
              pw.Container(
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  color: _bleuClair,
                  borderRadius: pw.BorderRadius.circular(6),
                  border: pw.Border.all(color: _bleu),
                ),
                child: pw.Column(
                  children: [
                    _ligneMontant('Prix total', formatFcfa(commande.prixTotal)),
                    if (paiements.isNotEmpty) ...[
                      pw.SizedBox(height: 4),
                      pw.Align(
                        alignment: pw.Alignment.centerLeft,
                        child: pw.Text(
                          nettoyer('Paiements reçus'),
                          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                        ),
                      ),
                      for (final (libelle, montant) in _lignesPaiements(paiements))
                        _ligneMontant('   $libelle', formatFcfa(montant), petit: true),
                      pw.SizedBox(height: 4),
                    ],
                    _ligneMontant('Déjà versé', formatFcfa(commande.avance)),
                    pw.Divider(color: _bleu, thickness: 0.6),
                    _ligneMontant(
                      'Reste à payer',
                      formatFcfa(commande.reste < 0 ? 0 : commande.reste),
                      gras: true,
                      couleur: commande.reste > 0 ? _rouge : _bleu,
                    ),
                  ],
                ),
              ),
            ],
            pw.Spacer(),
            if (commande.id != null) ...[
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.end,
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        nettoyer('Ticket commande n° ${commande.id}'),
                        style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
                      ),
                      pw.Text(
                        nettoyer('À présenter lors du retrait'),
                        style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
                      ),
                    ],
                  ),
                  pw.SizedBox(width: 10),
                  pw.BarcodeWidget(
                    barcode: pw.Barcode.qrCode(),
                    data: QrCommande.coder(commande.id!),
                    width: 54,
                    height: 54,
                  ),
                ],
              ),
              pw.SizedBox(height: 8),
            ],
            pw.Divider(color: _grisBord),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  nettoyer('Merci pour votre confiance.'),
                  style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                ),
                pw.Text(
                  nettoyer('Généré par Tail Pro'),
                  style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    return pdf.save();
  }

  /// Génère une étiquette atelier compacte (A6) avec QR code, sans montant,
  /// à agrafer sur le tissu ou le vêtement en cours de confection.
  static Future<Uint8List> genererEtiquetteCommande({
    required Commande commande,
    required Parametres parametres,
  }) async {
    final pdf = pw.Document();
    final ouvrage = commande.modelesNoms.isNotEmpty
        ? commande.modelesNoms
        : (commande.photosModele.isNotEmpty ? 'Modèle en photo' : 'Sur mesure');

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a6,
        margin: const pw.EdgeInsets.all(16),
        build: (_) => pw.Container(
          padding: const pw.EdgeInsets.all(12),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: _bleu, width: 1.5),
            borderRadius: pw.BorderRadius.circular(8),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Text(
                nettoyer(parametres.nomAtelier.toUpperCase()),
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  color: _bleu,
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                nettoyer('COMMANDE N° ${commande.id ?? '-'}'),
                style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
              ),
              pw.SizedBox(height: 10),
              if (commande.id != null)
                pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: QrCommande.coder(commande.id!),
                  width: 110,
                  height: 110,
                ),
              pw.SizedBox(height: 12),
              pw.Text(
                nettoyer(commande.clientNom),
                style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
                textAlign: pw.TextAlign.center,
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                nettoyer('$ouvrage (x${commande.quantite})'),
                style: const pw.TextStyle(fontSize: 10),
                textAlign: pw.TextAlign.center,
              ),
              pw.Spacer(),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: pw.BoxDecoration(
                  color: _bleuClair,
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Text(
                  nettoyer('Livraison : ${formatDateCourte(commande.dateRdv)}'),
                  style: pw.TextStyle(
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                    color: _bleu,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return pdf.save();
  }

  /// Génère la fiche de mesures A4 d'un client.
  static Future<Uint8List> genererFicheMesures({
    required Client client,
    required PriseMesure prise,
    required Parametres parametres,
  }) async {
    final pdf = pw.Document();
    final logo = await _chargerLogo(parametres.logo);
    final gabarit = libellesGabarit[prise.gabarit] ?? prise.gabarit;

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            _entete(
              titre: 'FICHE DE MESURES',
              sousTitre: '$gabarit · ${prise.libelleTypeVetement} · ${formatDateCourte(prise.date)}',
              parametres: parametres,
              logo: logo,
            ),
            pw.SizedBox(height: 16),
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                color: _grisFond,
                borderRadius: pw.BorderRadius.circular(6),
                border: pw.Border.all(color: _grisBord),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        nettoyer(client.nomComplet),
                        style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
                      ),
                      if (client.telephone.isNotEmpty)
                        pw.Text(
                          nettoyer('Tél : ${client.telephone}'),
                          style: const pw.TextStyle(fontSize: 10),
                        ),
                      if (client.quartier.isNotEmpty)
                        pw.Text(
                          nettoyer('Quartier : ${client.quartier}'),
                          style: const pw.TextStyle(fontSize: 10),
                        ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        nettoyer(client.sexe == 'H' ? 'Homme' : 'Femme'),
                        style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
                      ),
                      pw.Text(
                        nettoyer('Prise du ${formatDate(prise.date)}'),
                        style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 18),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                color: PdfColors.white,
                fontWeight: pw.FontWeight.bold,
                fontSize: 10,
              ),
              headerDecoration: pw.BoxDecoration(color: _bleu),
              cellStyle: const pw.TextStyle(fontSize: 10),
              oddRowDecoration: pw.BoxDecoration(color: _grisFond),
              cellPadding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              headers: [nettoyer('Mesure'), nettoyer('Valeur'), nettoyer('Remarque')],
              data: [
                for (final v in prise.valeurs)
                  [
                    nettoyer(v.libelle),
                    nettoyer('${formatValeur(v.valeur)} ${v.unite}'),
                    nettoyer(v.remarque),
                  ],
              ],
            ),
            if (prise.remarque.isNotEmpty) ...[
              pw.SizedBox(height: 14),
              pw.Container(
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: _grisBord),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Text(
                  nettoyer('Remarque : ${prise.remarque}'),
                  style: const pw.TextStyle(fontSize: 10),
                ),
              ),
            ],
            pw.Spacer(),
            pw.Divider(color: _grisBord),
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Text(
                nettoyer('${parametres.nomAtelier} · Tail Pro'),
                style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
              ),
            ),
          ],
        ),
      ),
    );
    return pdf.save();
  }

  /// Génère le bilan financier A4 de l'atelier (réservé à l'administrateur).
  static Future<Uint8List> genererBilanFinancier({
    required BilanFinancier bilan,
    required PeriodeFinances periode,
    required Parametres parametres,
    DateTime? maintenant,
  }) async {
    final pdf = pw.Document();
    final logo = await _chargerLogo(parametres.logo);
    final date = maintenant ?? DateTime.now();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (_) => [
          _entete(
            titre: 'BILAN FINANCIER',
            sousTitre: '${periode.libelle} · ${formatDateCourte(date)}',
            parametres: parametres,
            logo: logo,
          ),
          pw.SizedBox(height: 16),
          pw.Row(
            children: [
              _carteKpiPdf('Chiffre d\'affaires', formatFcfa(bilan.chiffreAffaires), _bleu),
              pw.SizedBox(width: 8),
              _carteKpiPdf('Encaissé', formatFcfa(bilan.encaisse), PdfColor.fromHex('#2E7D32')),
              pw.SizedBox(width: 8),
              _carteKpiPdf(
                'Reste à encaisser',
                formatFcfa(bilan.resteAEncaisser),
                bilan.resteAEncaisser > 0 ? _rouge : _bleu,
              ),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Text(
            nettoyer(
              'Commandes : ${bilan.nbCommandes} · Livrées : ${bilan.nbLivrees} · En retard : ${bilan.nbEnRetard}',
            ),
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey800),
          ),
          if (bilan.topModeles.isNotEmpty) ...[
            pw.SizedBox(height: 18),
            pw.Text(
              nettoyer('MODÈLES LES PLUS DEMANDÉS'),
              style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: _bleu),
            ),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                color: PdfColors.white,
                fontWeight: pw.FontWeight.bold,
                fontSize: 10,
              ),
              headerDecoration: pw.BoxDecoration(color: _bleu),
              cellStyle: const pw.TextStyle(fontSize: 10),
              oddRowDecoration: pw.BoxDecoration(color: _grisFond),
              headers: [nettoyer('Modèle'), nettoyer('Pièces')],
              data: [
                for (final (nom, nb) in bilan.topModeles) [nettoyer(nom), '$nb'],
              ],
            ),
          ],
          if (bilan.impayes.isNotEmpty) ...[
            pw.SizedBox(height: 18),
            pw.Text(
              nettoyer('IMPAYÉS / RESTES À ENCAISSER (${bilan.impayes.length})'),
              style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: _rouge),
            ),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                color: PdfColors.white,
                fontWeight: pw.FontWeight.bold,
                fontSize: 9,
              ),
              headerDecoration: pw.BoxDecoration(color: _rouge),
              cellStyle: const pw.TextStyle(fontSize: 9),
              oddRowDecoration: pw.BoxDecoration(color: _grisFond),
              headers: [
                nettoyer('Client'),
                nettoyer('Statut'),
                nettoyer('Total'),
                nettoyer('Versé'),
                nettoyer('Reste'),
              ],
              data: [
                for (final c in bilan.impayes)
                  [
                    nettoyer(c.clientNom),
                    nettoyer(c.statut.libelle),
                    nettoyer(formatFcfa(c.prixTotal)),
                    nettoyer(formatFcfa(c.avance)),
                    nettoyer(formatFcfa(c.reste)),
                  ],
              ],
            ),
          ],
        ],
      ),
    );
    return pdf.save();
  }

  static pw.Widget _carteKpiPdf(String libelle, String valeur, PdfColor couleur) => pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            color: _grisFond,
            borderRadius: pw.BorderRadius.circular(6),
            border: pw.Border.all(color: couleur, width: 1),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                nettoyer(libelle),
                style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                nettoyer(valeur),
                style: pw.TextStyle(
                  fontSize: 12,
                  fontWeight: pw.FontWeight.bold,
                  color: couleur,
                ),
              ),
            ],
          ),
        ),
      );

  /// Partage un fichier CSV via la feuille de partage Android.
  static Future<void> partagerCsv({
    required String contenuCsv,
    required String nomFichier,
    required String sujet,
  }) async {
    final dossier = await getTemporaryDirectory();
    final fichier = File(p.join(dossier.path, nomFichier));
    await fichier.writeAsString(contenuCsv, flush: true);
    await SharePlus.instance.share(ShareParams(
      files: [XFile(fichier.path, mimeType: 'text/csv')],
      subject: sujet,
    ));
  }

  /// Partage un PDF via la feuille de partage Android (WhatsApp, Drive, etc.).
  static Future<void> partagerPdf({
    required Uint8List bytes,
    required String nomFichier,
    required String sujet,
    String? texte,
  }) async {
    final dossier = await getTemporaryDirectory();
    final fichier = File(p.join(dossier.path, nomFichier));
    await fichier.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(ShareParams(
      files: [XFile(fichier.path, mimeType: 'application/pdf')],
      subject: sujet,
      text: texte,
    ));
  }

  /// Partage un texte brut (ex. reçu WhatsApp rapide).
  static Future<void> partagerTexte({required String texte, required String sujet}) =>
      SharePlus.instance.share(ShareParams(text: texte, subject: sujet));

  /// Ouvre l'aperçu d'impression / enregistrement PDF natif.
  static Future<void> imprimerPdf({
    required Uint8List bytes,
    required String nomDocument,
  }) =>
      Printing.layoutPdf(name: nomDocument, onLayout: (_) async => bytes);

  static Future<pw.MemoryImage?> _chargerLogo(String? chemin) async {
    if (chemin == null || chemin.isEmpty) return null;
    try {
      final f = File(chemin);
      if (!await f.exists()) return null;
      return pw.MemoryImage(await f.readAsBytes());
    } catch (_) {
      return null;
    }
  }

  static pw.Widget _entete({
    required String titre,
    required String sousTitre,
    required Parametres parametres,
    pw.MemoryImage? logo,
  }) =>
      pw.Container(
        padding: const pw.EdgeInsets.all(14),
        decoration: pw.BoxDecoration(
          color: _bleu,
          borderRadius: pw.BorderRadius.circular(8),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Row(
              children: [
                if (logo != null) ...[
                  pw.Container(
                    width: 40,
                    height: 40,
                    decoration: pw.BoxDecoration(
                      color: PdfColors.white,
                      borderRadius: pw.BorderRadius.circular(6),
                    ),
                    padding: const pw.EdgeInsets.all(2),
                    child: pw.Image(logo, fit: pw.BoxFit.contain),
                  ),
                  pw.SizedBox(width: 10),
                ],
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      nettoyer(parametres.nomAtelier),
                      style: pw.TextStyle(
                        color: PdfColors.white,
                        fontSize: 15,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    if (parametres.telephone.isNotEmpty)
                      pw.Text(
                        nettoyer(parametres.telephone),
                        style: const pw.TextStyle(color: PdfColors.white, fontSize: 10),
                      ),
                  ],
                ),
              ],
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  nettoyer(titre),
                  style: pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 12,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.Text(
                  nettoyer(sousTitre),
                  style: const pw.TextStyle(color: PdfColors.white, fontSize: 9),
                ),
              ],
            ),
          ],
        ),
      );

  static pw.Widget _ligneInfo(String libelle, String valeur, {bool gras = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(
              width: 95,
              child: pw.Text(
                nettoyer('$libelle :'),
                style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
              ),
            ),
            pw.Expanded(
              child: pw.Text(
                nettoyer(valeur),
                style: pw.TextStyle(
                  fontSize: 10,
                  fontWeight: gras ? pw.FontWeight.bold : pw.FontWeight.normal,
                ),
              ),
            ),
          ],
        ),
      );

  static pw.Widget _ligneMontant(
    String libelle,
    String valeur, {
    bool gras = false,
    bool petit = false,
    PdfColor? couleur,
  }) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              nettoyer(libelle),
              style: pw.TextStyle(
                fontSize: gras ? 11 : (petit ? 9 : 10),
                fontWeight: gras ? pw.FontWeight.bold : pw.FontWeight.normal,
                color: couleur,
              ),
            ),
            pw.Text(
              nettoyer(valeur),
              style: pw.TextStyle(
                fontSize: gras ? 11 : (petit ? 9 : 10),
                fontWeight: gras ? pw.FontWeight.bold : pw.FontWeight.normal,
                color: couleur,
              ),
            ),
          ],
        ),
      );
}
