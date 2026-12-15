import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tail_pro/models/commande.dart';
import 'package:tail_pro/models/parametres.dart';
import 'package:tail_pro/services/documents_pdf.dart';
import 'package:tail_pro/services/qr_commande.dart';

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  test('code et décode les QR codes de commandes Tail Pro', () {
    expect(QrCommande.coder(42), 'tailpro://cmd/42');
    expect(QrCommande.decoder('tailpro://cmd/42'), 42);
    expect(QrCommande.decoder('  TAILPRO://CMD/7  '), 7);

    // Cas invalides
    expect(QrCommande.decoder(null), isNull);
    expect(QrCommande.decoder(''), isNull);
    expect(QrCommande.decoder('https://example.com/42'), isNull);
    expect(QrCommande.decoder('tailpro://cmd/0'), isNull);
    expect(QrCommande.decoder('tailpro://cmd/-5'), isNull);
    expect(QrCommande.decoder('tailpro://cmd/abc'), isNull);
  });

  test('génère une étiquette atelier PDF valide avec QR code', () async {
    final bytes = await DocumentsPdf.genererEtiquetteCommande(
      commande: Commande(
        id: 15,
        clientId: 1,
        dateCommande: DateTime(2026, 12, 10),
        dateRdv: DateTime(2026, 12, 20),
        clientNom: 'Awa OUEDRAOGO',
        modelesNoms: 'Robe de soirée',
        quantite: 1,
      ),
      parametres: const Parametres(nomAtelier: 'Atelier Élégance'),
    );
    expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
  });
}
