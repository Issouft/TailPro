import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Codes PIN et codes de secours : seule une empreinte salée est enregistrée.
///
/// Le PIN protège l'accès à l'appli ; il ne chiffre pas la base (un téléphone
/// déverrouillé et branché à un ordinateur reste lisible).
abstract final class CodePin {
  static const longueurMin = 4;
  static const longueurMax = 6;

  /// 4 à 6 chiffres.
  static bool valide(String pin) => RegExp('^[0-9]{$longueurMin,$longueurMax}\$').hasMatch(pin);

  /// Empreinte à enregistrer : « v1$sel$sha256(sel:code) ».
  static String empreinte(String code, {String? sel}) {
    final s = sel ?? _alea(16, '0123456789abcdef');
    return 'v1\$$s\$${sha256.convert(utf8.encode('$s:$code'))}';
  }

  static bool verifier(String? empreinteEnregistree, String code) {
    if (empreinteEnregistree == null) return false;
    final parties = empreinteEnregistree.split('\$');
    if (parties.length != 3 || parties[0] != 'v1') return false;
    return empreinte(code, sel: parties[1]) == empreinteEnregistree;
  }

  /// Lettres et chiffres sans ceux qu'on confond à l'écrit (0/O, 1/I/L).
  static const _alphabetSecours = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

  /// Code de secours à recopier sur papier, au format « ABCD-EFGH ».
  static String nouveauCodeSecours() {
    final c = _alea(8, _alphabetSecours);
    return '${c.substring(0, 4)}-${c.substring(4)}';
  }

  /// Code de secours tel qu'il est vérifié : majuscules, sans tiret ni espace.
  static String normaliserSecours(String saisie) =>
      saisie.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');

  static String _alea(int n, String alphabet) {
    final r = Random.secure();
    return String.fromCharCodes(
      List.generate(n, (_) => alphabet.codeUnitAt(r.nextInt(alphabet.length))),
    );
  }
}
