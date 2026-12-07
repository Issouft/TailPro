import 'package:tail_pro/services/notifications.dart';
import 'package:tail_pro/services/rappels.dart';

/// Remplace les vraies notifications Android dans les tests : garde ce qui
/// aurait été programmé.
class FauxNotificateur implements Notificateur {
  final programmes = <List<Rappel>>[];
  int essais = 0;
  bool autorise = true;

  @override
  Future<void> programmer(List<Rappel> rappels) async => programmes.add(rappels);

  @override
  Future<void> tester() async => essais++;

  @override
  Future<bool> demanderAutorisation() async => autorise;

  @override
  Future<bool?> autorisees() async => autorise;
}
