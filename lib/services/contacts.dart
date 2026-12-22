import 'package:flutter_contacts/flutter_contacts.dart';

/// Données extraites d'un contact du téléphone pour pré-remplir une fiche client.
class ContactImporte {
  const ContactImporte({
    required this.nom,
    required this.prenom,
    required this.telephone,
  });

  final String nom;
  final String prenom;
  final String telephone;
}

/// Résultat d'une tentative d'import de contact.
enum StatutImportContact { ok, annule, permissionRefusee, indisponible }

/// Découpe proprement les champs nom/prénom d'un contact (fonction pure, testable).
ContactImporte decouperNomContact({
  required String displayName,
  String? firstName,
  String? lastName,
  String telephone = '',
}) {
  final f = (firstName ?? '').trim();
  final l = (lastName ?? '').trim();
  String nom;
  String prenom;
  if (l.isNotEmpty || f.isNotEmpty) {
    nom = l.isNotEmpty ? l : f;
    prenom = l.isNotEmpty ? f : '';
  } else {
    final morceaux = displayName.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (morceaux.isEmpty) {
      nom = '';
      prenom = '';
    } else if (morceaux.length == 1) {
      nom = morceaux.first;
      prenom = '';
    } else {
      prenom = morceaux.first;
      nom = morceaux.skip(1).join(' ');
    }
  }
  return ContactImporte(
    nom: nom,
    prenom: prenom,
    telephone: telephone.trim(),
  );
}

/// Ouvre le sélecteur de contacts natif du téléphone.
abstract final class ContactsService {
  static Future<(StatutImportContact, ContactImporte?)> choisir() async {
    try {
      final statut = await FlutterContacts.permissions.request(PermissionType.read);
      final autorise = statut == PermissionStatus.granted || statut == PermissionStatus.limited;
      if (!autorise) return (StatutImportContact.permissionRefusee, null);

      final contact = await FlutterContacts.native.showPicker(
        properties: const {ContactProperty.name, ContactProperty.phone},
      );
      if (contact == null) return (StatutImportContact.annule, null);

      final tel = contact.phones.isNotEmpty ? contact.phones.first.number : '';
      final importe = decouperNomContact(
        displayName: contact.displayName ?? '',
        firstName: contact.name?.first,
        lastName: contact.name?.last,
        telephone: tel,
      );
      return (StatutImportContact.ok, importe);
    } catch (_) {
      return (StatutImportContact.indisponible, null);
    }
  }
}
