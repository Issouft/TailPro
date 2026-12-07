import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../core/format.dart';
import '../repositories/commande_repository.dart';
import '../repositories/parametres_repository.dart';
import '../repositories/rdv_repository.dart';
import 'rappels.dart';

/// Ce que l'appli demande au téléphone. Remplacé par un faux dans les tests.
abstract class Notificateur {
  /// Remplace tous les rappels programmés par [rappels].
  Future<void> programmer(List<Rappel> rappels);

  /// Affiche tout de suite une notification d'essai.
  Future<void> tester();

  /// Demande l'autorisation d'afficher des notifications (Android 13 et plus).
  /// Renvoie vrai si elles sont autorisées.
  Future<bool> demanderAutorisation();

  /// Vrai si les notifications sont autorisées, null si on ne sait pas.
  Future<bool?> autorisees();
}

/// Notifications locales Android : rien ne passe par Internet.
class NotificateurAndroid implements Notificateur {
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _init;

  static const _canal = AndroidNotificationDetails(
    'rappels',
    'Rappels de l\'atelier',
    channelDescription: 'Livraisons du jour, rendez-vous et commandes en retard',
    importance: Importance.high,
    priority: Priority.high,
  );

  bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  AndroidFlutterLocalNotificationsPlugin? get _androidPlugin =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  Future<void> _pret() => _init ??= _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@drawable/ic_notification'),
        ),
      );

  NotificationDetails _details(String corps) => NotificationDetails(
        android: AndroidNotificationDetails(
          _canal.channelId,
          _canal.channelName,
          channelDescription: _canal.channelDescription,
          importance: _canal.importance,
          priority: _canal.priority,
          styleInformation: BigTextStyleInformation(corps),
        ),
      );

  @override
  Future<void> programmer(List<Rappel> rappels) async {
    if (!_android) return;
    await _pret();
    await _plugin.cancelAll();
    for (final r in rappels) {
      await _plugin.zonedSchedule(
        id: r.id,
        title: r.titre,
        body: r.corps,
        // L'instant exact compte, pas le fuseau : l'heure UTC équivalente suffit
        // (et évite d'embarquer la base des fuseaux horaires).
        scheduledDate: tz.TZDateTime.from(r.quand, tz.UTC),
        notificationDetails: _details(r.corps),
        // Alarme « non exacte » : aucune autorisation spéciale (Android 14),
        // le téléphone peut la décaler de quelques minutes pour économiser la batterie.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }

  @override
  Future<void> tester() async {
    if (!_android) return;
    await _pret();
    const corps = 'Les rappels de l\'atelier s\'afficheront comme ceci.';
    await _plugin.show(id: 1, title: 'Tail Pro', body: corps, notificationDetails: _details(corps));
  }

  @override
  Future<bool> demanderAutorisation() async {
    if (!_android) return false;
    await _pret();
    return await _androidPlugin?.requestNotificationsPermission() ?? false;
  }

  @override
  Future<bool?> autorisees() async {
    if (!_android) return null;
    await _pret();
    return _androidPlugin?.areNotificationsEnabled();
  }
}

/// Recalcule et reprogramme les rappels à partir de la base.
class RappelsService {
  RappelsService({
    required this.commandes,
    required this.rdvs,
    required this.parametres,
    required this.notificateur,
  });

  final CommandeRepository commandes;
  final RdvRepository rdvs;
  final ParametresRepository parametres;
  final Notificateur notificateur;

  Future<void>? _enCours;
  bool _aRefaire = false;

  /// Plusieurs appels rapprochés (enregistrement puis rafraîchissement…) ne
  /// donnent lieu qu'à un seul calcul supplémentaire. Ne lève jamais d'erreur :
  /// un rappel manqué ne doit pas empêcher d'enregistrer une commande.
  Future<void> replanifier() {
    if (_enCours != null) {
      _aRefaire = true;
      return _enCours!;
    }
    return _enCours = _boucle().whenComplete(() => _enCours = null);
  }

  Future<void> _boucle() async {
    do {
      _aRefaire = false;
      try {
        await notificateur.programmer(await calculer(DateTime.now()));
      } catch (e, pile) {
        debugPrint('Rappels non programmés : $e\n$pile');
      }
    } while (_aRefaire);
  }

  Future<List<Rappel>> calculer(DateTime maintenant) async {
    final j = jour(maintenant);
    return planifierRappels(
      commandes: await commandes.liste(FiltreCommandes.enCours),
      rendezVous: await rdvs.entre(j, j.add(const Duration(days: joursDeRappels + 1))),
      parametres: await parametres.lire(),
      maintenant: maintenant,
    );
  }
}
