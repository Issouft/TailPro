import 'package:intl/intl.dart';

final _fcfa = NumberFormat('#,##0', 'fr');

/// Montants en FCFA, sans décimales.
String formatFcfa(int montant) => '${_fcfa.format(montant)} FCFA';

/// Lit un montant saisi ("15 000", "15000") ; null si vide.
int? lireMontant(String texte) {
  final chiffres = texte.replaceAll(RegExp(r'\D'), '');
  return chiffres.isEmpty ? null : int.tryParse(chiffres);
}

String formatHeure(DateTime d) => DateFormat('HH:mm').format(d);

/// "Aujourd'hui", "Demain", "Hier" ou la date complète.
String formatJourRelatif(DateTime d, [DateTime? maintenant]) {
  final m = maintenant ?? DateTime.now();
  // En UTC, pour qu'un changement d'heure ne fausse pas le nombre de jours.
  final ecart = DateTime.utc(d.year, d.month, d.day)
      .difference(DateTime.utc(m.year, m.month, m.day))
      .inDays;
  return switch (ecart) {
    0 => 'Aujourd\'hui',
    1 => 'Demain',
    -1 => 'Hier',
    _ => formatDate(d),
  };
}

String formatDate(DateTime d) => DateFormat('EEE d MMM y', 'fr').format(d);
String formatDateCourte(DateTime d) => DateFormat('dd/MM/yyyy').format(d);

/// Date sans l'heure, utilisée comme clé de jour.
DateTime jour(DateTime d) => DateTime(d.year, d.month, d.day);

/// Stockage en base : 'yyyy-MM-dd'.
String isoJour(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

/// Numéro au format international pour WhatsApp (Burkina Faso : +226, 8 chiffres).
String telephoneInternational(String tel) {
  var chiffres = tel.replaceAll(RegExp(r'\D'), '');
  if (chiffres.startsWith('00')) chiffres = chiffres.substring(2);
  if (chiffres.length == 8) chiffres = '226$chiffres';
  return chiffres;
}

/// Numéro réduit à ses chiffres, pour comparer (détection de doublons).
String telephoneNormalise(String tel) {
  final chiffres = telephoneInternational(tel);
  return chiffres.length > 8 ? chiffres.substring(chiffres.length - 8) : chiffres;
}
