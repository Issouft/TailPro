import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Données extraites d'un QR code d'invitation Tail Pro.
class DonneesQrInvitation {
  const DonneesQrInvitation({
    required this.atelierId,
    required this.inviteId,
    required this.token,
  });

  final String atelierId;
  final String inviteId;
  final String token;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DonneesQrInvitation &&
          atelierId == other.atelierId &&
          inviteId == other.inviteId &&
          token == other.token;

  @override
  int get hashCode => Object.hash(atelierId, inviteId, token);
}

/// Encodage, décodage et hachage cryptographique des QR codes de liaison d'atelier.
/// Format : `tailpro://join?a=<atelierId>&i=<inviteId>&t=<token>`
abstract final class QrInvitation {
  static const scheme = 'tailpro';
  static const host = 'join';

  /// Génère un jeton aléatoire cryptographique de 16 octets (base64url sans padding).
  static String genererToken() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  /// Empreinte SHA-256 hexadécimale du jeton (stockée dans Firestore).
  static String hasherToken(String token) =>
      sha256.convert(utf8.encode(token.trim())).toString();

  /// Vérifie en temps constant si [tokenSaisi] correspond à [hashAttendu].
  static bool verifierToken(String tokenSaisi, String hashAttendu) {
    final h = hasherToken(tokenSaisi);
    if (h.length != hashAttendu.length) return false;
    var diff = 0;
    for (var i = 0; i < h.length; i++) {
      diff |= h.codeUnitAt(i) ^ hashAttendu.codeUnitAt(i);
    }
    return diff == 0;
  }

  /// Encode les paramètres de l'invitation en URI QR.
  static String coder({
    required String atelierId,
    required String inviteId,
    required String token,
  }) =>
      Uri(
        scheme: scheme,
        host: host,
        queryParameters: {'a': atelierId, 'i': inviteId, 't': token},
      ).toString();

  /// Décode une chaîne scannée ou collée. Renvoie null si le format est invalide.
  static DonneesQrInvitation? decoder(String? brut) {
    if (brut == null) return null;
    final uri = Uri.tryParse(brut.trim());
    if (uri == null) return null;
    if (uri.scheme.toLowerCase() != scheme || uri.host.toLowerCase() != host) return null;
    final a = uri.queryParameters['a']?.trim();
    final i = uri.queryParameters['i']?.trim();
    final t = uri.queryParameters['t']?.trim();
    if (a == null || a.isEmpty || i == null || i.isEmpty || t == null || t.length < 8) {
      return null;
    }
    return DonneesQrInvitation(atelierId: a, inviteId: i, token: t);
  }
}
