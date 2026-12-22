import 'package:flutter_test/flutter_test.dart';
import 'package:tail_pro/models/permissions.dart';
import 'package:tail_pro/services/atelier_service.dart';
import 'package:tail_pro/services/auth_service.dart';
import 'package:tail_pro/services/qr_invitation.dart';

void main() {
  group('PermissionsAtelier & RolePreset', () {
    test('sérialise et désérialise correctement les permissions en JSON', () {
      const p = PermissionsAtelier(
        voirFinances: true,
        encaisser: true,
        supprimer: false,
        gererCatalogue: true,
        gererParametres: false,
        gererEquipe: false,
      );
      final relu = PermissionsAtelier.fromJson(p.toJson());
      expect(relu, p);
      expect(relu.estComplet, isFalse);
      expect(relu.detecterRolePreset(), RolePreset.personnalise);
    });

    test('détecte automatiquement les préréglages standards', () {
      expect(RolePreset.gerant.permissionsParDefaut.detecterRolePreset(), RolePreset.gerant);
      expect(
        RolePreset.receptionniste.permissionsParDefaut.detecterRolePreset(),
        RolePreset.receptionniste,
      );
      expect(RolePreset.tailleur.permissionsParDefaut.detecterRolePreset(), RolePreset.tailleur);
      expect(
        PermissionsAtelier.toutes.detecterRolePreset(estProprietaire: true),
        RolePreset.chefAtelier,
      );
    });
  });

  group('QrInvitation', () {
    test('encode et décode un QR code d\'invitation valide', () {
      final token = QrInvitation.genererToken();
      final qr = QrInvitation.coder(atelierId: 'at-42', inviteId: 'inv-9', token: token);
      expect(qr, startsWith('tailpro://join?'));

      final decoded = QrInvitation.decoder(qr);
      expect(decoded, isNotNull);
      expect(decoded!.atelierId, 'at-42');
      expect(decoded.inviteId, 'inv-9');
      expect(decoded.token, token);

      final hash = QrInvitation.hasherToken(token);
      expect(QrInvitation.verifierToken(token, hash), isTrue);
      expect(QrInvitation.verifierToken('mauvais-token', hash), isFalse);
    });

    test('rejette les QR codes non conformes', () {
      expect(QrInvitation.decoder(null), isNull);
      expect(QrInvitation.decoder('tailpro://cmd/12'), isNull);
      expect(QrInvitation.decoder('https://example.com'), isNull);
      expect(QrInvitation.decoder('tailpro://join?a=1&i=2&t=court'), isNull);
    });
  });

  group('AtelierServiceMemoire — Flux invitation QR & révocation', () {
    late AtelierServiceMemoire service;
    const chef = CompteCloud(uid: 'chef-1', email: 'chef@atelier.bf', nom: 'Issouf');
    const employe = CompteCloud(uid: 'emp-1', email: 'awa@atelier.bf', nom: 'Awa');

    setUp(() => service = AtelierServiceMemoire());
    tearDown(() => service.dispose());

    test('crée un atelier, invite un employé par QR (usage unique), modifie ses droits puis révoque', () async {
      final cree = await service.creerAtelier(compte: chef, nomAtelier: 'Atelier Faso');
      expect(cree.membre.estProprietaire, isTrue);
      expect(cree.membre.permissions, PermissionsAtelier.toutes);

      final invCreee = await service.creerInvitation(
        atelierId: cree.atelier.id,
        atelierNom: cree.atelier.nom,
        creeParUid: chef.uid,
        rolePreset: RolePreset.receptionniste,
        permissions: RolePreset.receptionniste.permissionsParDefaut,
        validite: const Duration(minutes: 15),
        maxUtilisations: 1,
      );

      final donnees = QrInvitation.decoder(invCreee.qrData)!;
      final verifiee = await service.verifierInvitation(donnees);
      expect(verifiee.atelierNom, 'Atelier Faso');
      expect(verifiee.permissions.voirFinances, isTrue);
      expect(verifiee.permissions.supprimer, isFalse);

      final rejoint = await service.rejoindreAtelier(compte: employe, donnees: donnees);
      expect(rejoint.membre.estProprietaire, isFalse);
      expect(rejoint.membre.permissions.encaisser, isTrue);
      expect(rejoint.membre.permissions.gererParametres, isFalse);

      // Usage unique : une deuxième tentative échoue.
      await expectLater(
        () => service.verifierInvitation(donnees),
        throwsA(isA<AtelierException>()),
      );

      // Modification des permissions en direct.
      const nouvelles = PermissionsAtelier(voirFinances: false, gererCatalogue: true);
      await service.modifierPermissions(
        atelierId: cree.atelier.id,
        memberUid: employe.uid,
        rolePreset: RolePreset.personnalise,
        permissions: nouvelles,
      );
      final apresModif = await service
          .ecouterMonMembre(atelierId: cree.atelier.id, userUid: employe.uid)
          .first;
      expect(apresModif?.permissions, nouvelles);

      // Révocation : le flux renvoie null.
      await service.revoquerMembre(atelierId: cree.atelier.id, memberUid: employe.uid);
      final apresRevoc = await service
          .ecouterMonMembre(atelierId: cree.atelier.id, userUid: employe.uid)
          .first;
      expect(apresRevoc, isNull);
    });
  });
}
