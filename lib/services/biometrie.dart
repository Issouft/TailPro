import 'package:local_auth/local_auth.dart';

/// Abstraction du déverrouillage biométrique (empreinte / reconnaissance faciale),
/// facilement remplaçable dans les tests.
abstract class VerificateurBiometrie {
  /// Vrai si le téléphone dispose d'une biométrie configurée et utilisable.
  Future<bool> disponible();

  /// Demande l'authentification biométrique ; renvoie vrai si réussie.
  Future<bool> authentifier(String motif);
}

/// Implémentation réelle via `local_auth`.
class BiometrieLocale implements VerificateurBiometrie {
  BiometrieLocale([LocalAuthentication? auth]) : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  @override
  Future<bool> disponible() async {
    try {
      final supporte = await _auth.isDeviceSupported();
      final peut = await _auth.canCheckBiometrics;
      return supporte && peut;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authentifier(String motif) async {
    try {
      return await _auth.authenticate(
        localizedReason: motif,
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      return false;
    }
  }
}
