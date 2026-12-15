/// Format des QR codes imprimés sur les reçus et les étiquettes de vêtements Tail Pro.
abstract final class QrCommande {
  static const prefixe = 'tailpro://cmd/';

  /// Encode l'identifiant d'une commande en URI QR (`tailpro://cmd/42`).
  static String coder(int commandeId) => '$prefixe$commandeId';

  /// Décode un QR code scanné ; renvoie l'identifiant de la commande ou null
  /// si le code n'est pas un ticket Tail Pro valide.
  static int? decoder(String? brut) {
    if (brut == null) return null;
    final t = brut.trim();
    if (!t.toLowerCase().startsWith(prefixe)) return null;
    final reste = t.substring(prefixe.length).trim();
    if (!RegExp(r'^[0-9]+$').hasMatch(reste)) return null;
    final id = int.tryParse(reste);
    return (id != null && id > 0) ? id : null;
  }
}
