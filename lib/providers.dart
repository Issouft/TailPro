import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'core/database.dart';
import 'core/format.dart';
import 'models/client.dart';
import 'models/commande.dart';
import 'models/invitation_atelier.dart';
import 'models/membre_atelier.dart';
import 'models/mesure.dart';
import 'models/modele.dart';
import 'models/paiement.dart';
import 'models/parametres.dart';
import 'models/permissions.dart';
import 'models/rendez_vous.dart';
import 'models/suivi_client.dart';
import 'models/utilisateur.dart';
import 'repositories/client_repository.dart';
import 'repositories/commande_repository.dart';
import 'repositories/etat_synchro_repository.dart';
import 'repositories/mesure_repository.dart';
import 'repositories/modele_repository.dart';
import 'repositories/parametres_repository.dart';
import 'repositories/rdv_repository.dart';
import 'repositories/utilisateur_repository.dart';
import 'services/atelier_service.dart';
import 'services/auth_service.dart';
import 'services/biometrie.dart';
import 'services/date_livraison.dart';
import 'services/finances.dart';
import 'services/notifications.dart';
import 'services/photo_sync_service.dart';
import 'services/sauvegarde.dart';
import 'services/sync_service.dart';

/// Fourni au démarrage dans main.dart (ProviderScope.overrides).
final databaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('databaseProvider doit être surchargé'),
);

/// Installe une nouvelle base (après une restauration) : fourni par TailProRacine.
final remplacerBaseProvider = Provider<void Function(AppDatabase)>(
  (ref) => throw UnimplementedError('remplacerBaseProvider doit être surchargé'),
);

/// Sauvegarde et restauration, avec les dossiers du téléphone.
final sauvegardeProvider = FutureProvider<Sauvegarde>((ref) async {
  final docs = await getApplicationDocumentsDirectory();
  return Sauvegarde(
    cheminBase: await AppDatabase.cheminParDefaut(),
    dossierPhotos: p.join(docs.path, 'photos'),
    dossierTravail: p.join((await getTemporaryDirectory()).path, 'sauvegardes'),
    dossierSecours: p.join(docs.path, 'sauvegardes'),
  );
});

final clientRepositoryProvider =
    Provider((ref) => ClientRepository(ref.watch(databaseProvider).db));
final mesureRepositoryProvider =
    Provider((ref) => MesureRepository(ref.watch(databaseProvider).db));
final parametresRepositoryProvider =
    Provider((ref) => ParametresRepository(ref.watch(databaseProvider).db));
final modeleRepositoryProvider =
    Provider((ref) => ModeleRepository(ref.watch(databaseProvider).db));
final commandeRepositoryProvider =
    Provider((ref) => CommandeRepository(ref.watch(databaseProvider).db));
final rdvRepositoryProvider = Provider((ref) => RdvRepository(ref.watch(databaseProvider).db));
final utilisateurRepositoryProvider =
    Provider((ref) => UtilisateurRepository(ref.watch(databaseProvider).db));
final etatSynchroRepositoryProvider =
    Provider((ref) => EtatSynchroRepository(ref.watch(databaseProvider).db));

// ---------------------------------------------------------------- Authentification cloud & Atelier

/// Active le parcours de connexion cloud (Firebase Auth + Atelier + QR).
/// Reste `false` en mode 100 % local (ou dans les tests hors-ligne existants)
/// et est activé lorsque le backend cloud est configuré.
final cloudAuthActiveProvider = Provider<bool>((ref) => false);

final authServiceProvider = Provider<AuthService>((ref) => AuthServiceMemoire());
final atelierServiceProvider = Provider<AtelierService>((ref) => AtelierServiceMemoire());
final syncBackendProvider = Provider<SyncBackend>((ref) => SyncBackendMemoire());
final photoStorageBackendProvider = Provider<PhotoStorageBackend?>((ref) => null);

final authStateProvider = StreamProvider<CompteCloud?>(
  (ref) => ref.watch(authServiceProvider).etatConnexion,
);

final etatSynchroLocalProvider = FutureProvider<EtatSynchroLocal>(
  (ref) => ref.watch(etatSynchroRepositoryProvider).lire(),
);

final membresAtelierProvider = StreamProvider.family<List<MembreAtelier>, String>(
  (ref, atelierId) => ref.watch(atelierServiceProvider).ecouterMembres(atelierId),
);

final invitationsAtelierProvider = StreamProvider.family<List<InvitationAtelier>, String>(
  (ref, atelierId) => ref.watch(atelierServiceProvider).ecouterInvitations(atelierId),
);

/// Écoute en temps réel les droits du membre connecté dans son atelier cloud.
final monMembreStreamProvider = StreamProvider<MembreAtelier?>((ref) {
  final etat = ref.watch(etatSynchroLocalProvider).value;
  final compte = ref.watch(authStateProvider).value;
  final atelierId = etat?.atelierId;
  final uid = compte?.uid ?? etat?.userUid;
  if (atelierId == null || atelierId.isEmpty || uid == null || uid.isEmpty) {
    return Stream.value(null);
  }
  return ref.watch(atelierServiceProvider).ecouterMonMembre(
        atelierId: atelierId,
        userUid: uid,
      );
});

// ---------------------------------------------------------------- Synchronisation

final syncServiceProvider = Provider<SyncService>(
  (ref) => SyncService(
    db: ref.watch(databaseProvider).db,
    etatRepo: ref.watch(etatSynchroRepositoryProvider),
    backend: ref.watch(syncBackendProvider),
  ),
);

final photoSyncServiceProvider = Provider<PhotoSyncService>(
  (ref) => PhotoSyncService(
    db: ref.watch(databaseProvider).db,
    backend: ref.watch(photoStorageBackendProvider),
  ),
);

class EtatSynchroUi {
  const EtatSynchroUi({
    this.enCours = false,
    this.enAttente = 0,
    this.derniereSynchro,
    this.erreur,
  });

  final bool enCours;
  final int enAttente;
  final DateTime? derniereSynchro;
  final String? erreur;

  EtatSynchroUi copyWith({
    bool? enCours,
    int? enAttente,
    DateTime? derniereSynchro,
    String? erreur,
    bool effacerErreur = false,
  }) =>
      EtatSynchroUi(
        enCours: enCours ?? this.enCours,
        enAttente: enAttente ?? this.enAttente,
        derniereSynchro: derniereSynchro ?? this.derniereSynchro,
        erreur: effacerErreur ? null : (erreur ?? this.erreur),
      );
}

class SyncController extends Notifier<EtatSynchroUi> {
  @override
  EtatSynchroUi build() => const EtatSynchroUi();

  Future<void> actualiserCompteur() async {
    final n = await ref.read(syncServiceProvider).compterEnAttente();
    state = state.copyWith(enAttente: n);
  }

  Future<ResultatSynchro?> synchroniser() async {
    if (state.enCours) return null;
    state = state.copyWith(enCours: true, effacerErreur: true);
    try {
      final service = ref.read(syncServiceProvider);
      final res = await service.synchroniser();
      final etat = await ref.read(etatSynchroRepositoryProvider).lire();
      if (etat.atelierId != null && etat.atelierId!.isNotEmpty) {
        await ref.read(photoSyncServiceProvider).envoyerEnAttente(etat.atelierId!);
      }
      final restant = await service.compterEnAttente();
      state = state.copyWith(
        enCours: false,
        enAttente: restant,
        derniereSynchro: DateTime.now(),
      );
      if (res.recus > 0 || res.suppressionsRecues > 0) {
        ref.invalidate(clientsProvider);
        ref.invalidate(commandesProvider);
        ref.invalidate(modelesProvider);
        ref.invalidate(activiteProvider);
        ref.invalidate(agendaProvider);
        ref.invalidate(agendaMoisProvider);
        ref.invalidate(suiviClientsProvider);
        ref.invalidate(financesProvider);
        ref.invalidate(periodesProvider);
        ref.invalidate(champsMesureProvider);
        ref.invalidate(tousChampsMesureProvider);
      }
      return res;
    } catch (e) {
      state = state.copyWith(enCours: false, erreur: '$e');
      return null;
    }
  }
}

final syncControllerProvider =
    NotifierProvider<SyncController, EtatSynchroUi>(SyncController.new);

// ---------------------------------------------------------------- Utilisateurs, session

final utilisateursProvider = FutureProvider<List<Utilisateur>>(
  (ref) => ref.watch(utilisateurRepositoryProvider).liste(),
);

/// Personne connectée (null : écran du code PIN).
class Session extends Notifier<Utilisateur?> {
  @override
  Utilisateur? build() => null;

  void ouvrir(Utilisateur u) => state = u;

  /// Reprend la personne connectée dans une liste relue (nom ou rôle changés).
  void actualiser(List<Utilisateur> utilisateurs) {
    final id = state?.id;
    if (id == null) return;
    state = utilisateurs.where((u) => u.id == id).firstOrNull;
  }
}

final sessionProvider = NotifierProvider<Session, Utilisateur?>(Session.new);

/// Permissions effectives de la personne connectée (cloud temps réel, cache hors-ligne,
/// ou rôle local Administrateur/Employé en mode hors-ligne pur).
final permissionsProvider = Provider<PermissionsAtelier>((ref) {
  final cloudActif = ref.watch(cloudAuthActiveProvider);
  final etatLocal = ref.watch(etatSynchroLocalProvider).value;
  if (cloudActif && (etatLocal?.estRattache ?? false)) {
    final live = ref.watch(monMembreStreamProvider).value;
    if (live != null) {
      return live.estProprietaire ? PermissionsAtelier.toutes : live.permissions;
    }
    return etatLocal!.estProprietaire ? PermissionsAtelier.toutes : etatLocal.permissions;
  }
  final local = ref.watch(sessionProvider);
  if (local == null) return PermissionsAtelier.aucune;
  return local.estAdmin ? PermissionsAtelier.toutes : PermissionsAtelier.aucune;
});

final peutVoirFinancesProvider =
    Provider<bool>((ref) => ref.watch(permissionsProvider).voirFinances);
final peutEncaisserProvider =
    Provider<bool>((ref) => ref.watch(permissionsProvider).encaisser);
final peutSupprimerProvider =
    Provider<bool>((ref) => ref.watch(permissionsProvider).supprimer);
final peutGererCatalogueProvider =
    Provider<bool>((ref) => ref.watch(permissionsProvider).gererCatalogue);
final peutGererParametresProvider =
    Provider<bool>((ref) => ref.watch(permissionsProvider).gererParametres);
final peutGererEquipeProvider =
    Provider<bool>((ref) => ref.watch(permissionsProvider).gererEquipe);

/// Droits d'administrateur (compatibilité avec les écrans existants).
final estAdminProvider = Provider<bool>((ref) => ref.watch(permissionsProvider).estComplet);

/// À appeler après toute modification des utilisateurs.
Future<void> rafraichirUtilisateurs(WidgetRef ref) async {
  ref.invalidate(utilisateursProvider);
  final liste = await ref.read(utilisateursProvider.future);
  ref.read(sessionProvider.notifier).actualiser(liste);
}

// ---------------------------------------------------------------- Rappels

/// Surchargé dans les tests par un faux vérificateur biométrique.
final biometrieProvider = Provider<VerificateurBiometrie>((ref) => BiometrieLocale());

/// Surchargé dans les tests par un faux notificateur.
final notificateurProvider = Provider<Notificateur>((ref) => NotificateurAndroid());

final rappelsProvider = Provider((ref) => RappelsService(
      commandes: ref.watch(commandeRepositoryProvider),
      rdvs: ref.watch(rdvRepositoryProvider),
      parametres: ref.watch(parametresRepositoryProvider),
      notificateur: ref.watch(notificateurProvider),
    ));

/// Reprogramme les rappels du téléphone (en arrière-plan, sans attendre).
void replanifierRappels(WidgetRef ref) => ref.read(rappelsProvider).replanifier();

// ---------------------------------------------------------------- Clients, mesures

final clientsProvider = FutureProvider.family<List<Client>, String>(
  (ref, recherche) => ref.watch(clientRepositoryProvider).rechercher(recherche),
);

final clientProvider = FutureProvider.family<Client?, int>(
  (ref, id) => ref.watch(clientRepositoryProvider).parId(id),
);

final historiqueMesuresProvider = FutureProvider.family<List<PriseMesure>, int>(
  (ref, clientId) => ref.watch(mesureRepositoryProvider).historique(clientId),
);

final champsMesureProvider = FutureProvider.family<List<ChampMesure>, String>(
  (ref, gabarit) => ref.watch(mesureRepositoryProvider).champs(gabarit),
);

/// Tous les champs d'un gabarit, masqués compris (écran Paramètres).
final tousChampsMesureProvider = FutureProvider.family<List<ChampMesure>, String>(
  (ref, gabarit) => ref.watch(mesureRepositoryProvider).champs(gabarit, actifsSeulement: false),
);

// ---------------------------------------------------------------- Paramètres

final parametresProvider = FutureProvider<Parametres>(
  (ref) => ref.watch(parametresRepositoryProvider).lire(),
);

final periodesProvider = FutureProvider<List<PeriodeForteDemande>>(
  (ref) => ref.watch(parametresRepositoryProvider).periodes(),
);

final calculDateProvider = FutureProvider<CalculDateLivraison>((ref) async {
  return CalculDateLivraison(
    await ref.watch(parametresProvider.future),
    periodes: await ref.watch(periodesProvider.future),
  );
});

// ---------------------------------------------------------------- Modèles

/// Paramètre : vrai pour les modèles archivés.
final modelesProvider = FutureProvider.family<List<Modele>, bool>(
  (ref, archives) => ref.watch(modeleRepositoryProvider).liste(archives: archives),
);

// ---------------------------------------------------------------- Commandes

final commandesProvider = FutureProvider.family<List<Commande>, FiltreCommandes>(
  (ref, filtre) => ref.watch(commandeRepositoryProvider).liste(filtre),
);

final commandeProvider = FutureProvider.family<Commande?, int>(
  (ref, id) => ref.watch(commandeRepositoryProvider).parId(id),
);

/// Historique des paiements d'une commande.
final paiementsProvider = FutureProvider.family<List<Paiement>, int>(
  (ref, commandeId) => ref.watch(commandeRepositoryProvider).paiements(commandeId),
);

final commandesClientProvider = FutureProvider.family<List<Commande>, int>(
  (ref, clientId) => ref.watch(commandeRepositoryProvider).parClient(clientId),
);

final rdvsClientProvider = FutureProvider.family<List<RendezVous>, int>(
  (ref, clientId) => ref.watch(rdvRepositoryProvider).parClient(clientId),
);

/// Statut affiché à côté de chaque client dans la liste (clé : id du client).
final suiviClientsProvider = FutureProvider<Map<int, SuiviClient>>(
  (ref) => ref.watch(commandeRepositoryProvider).suiviParClient(DateTime.now()),
);

/// Tableau de bord de l'accueil.
class Activite {
  const Activite({
    required this.aujourdhui,
    required this.enRetard,
    required this.pretes,
    required this.rdvsAujourdhui,
    required this.nbEnCours,
  });

  final List<Commande> aujourdhui;
  final List<Commande> enRetard;
  final List<Commande> pretes;
  final List<RendezVous> rdvsAujourdhui;

  /// Commandes strictement « En couture » (distinctes des commandes « Prêtes »).
  final int nbEnCours;

  /// Rendez-vous du jour encore à faire (statut 'prevu').
  int get nbRdvsPrevusAujourdhui => rdvsAujourdhui.where((r) => r.statut == 'prevu').length;
}

final activiteProvider = FutureProvider<Activite>((ref) async {
  final repo = ref.watch(commandeRepositoryProvider);
  final rdvRepo = ref.watch(rdvRepositoryProvider);
  final j = jour(DateTime.now());
  final actives = await repo.liste(FiltreCommandes.enCours);
  return Activite(
    aujourdhui: await repo.livraisonsEntre(j, j),
    enRetard: await repo.enRetard(j),
    pretes: actives.where((c) => c.statut == StatutCommande.prete).toList(),
    rdvsAujourdhui: await rdvRepo.entre(j, j.add(const Duration(days: 1))),
    nbEnCours: actives.where((c) => c.statut == StatutCommande.enCours).length,
  );
});

/// Bilan financier sur la période choisie (réservé à l'administrateur).
final financesProvider =
    FutureProvider.family<BilanFinancier, PeriodeFinances>((ref, periode) async {
  final toutes = await ref.watch(commandeRepositoryProvider).liste(FiltreCommandes.toutes);
  return calculerBilanFinancier(toutes, periode: periode);
});

// ---------------------------------------------------------------- Agenda

/// Une journée de l'agenda : livraisons prévues et rendez-vous.
class JourneeAgenda {
  JourneeAgenda(this.jour);

  final DateTime jour;
  final List<Commande> livraisons = [];
  final List<RendezVous> rendezVous = [];
}

/// Agenda des [nbJours] prochains jours, à partir d'aujourd'hui (jours vides exclus).
final agendaProvider = FutureProvider.family<List<JourneeAgenda>, int>((ref, nbJours) async {
  final debut = jour(DateTime.now());
  final fin = debut.add(Duration(days: nbJours));
  final livraisons =
      await ref.watch(commandeRepositoryProvider).livraisonsEntre(debut, fin);
  final rdvs = await ref.watch(rdvRepositoryProvider).entre(debut, fin.add(const Duration(days: 1)));
  final jours = <DateTime, JourneeAgenda>{};
  for (final c in livraisons) {
    jours.putIfAbsent(jour(c.dateRdv), () => JourneeAgenda(jour(c.dateRdv))).livraisons.add(c);
  }
  for (final r in rdvs) {
    jours.putIfAbsent(jour(r.dateHeure), () => JourneeAgenda(jour(r.dateHeure))).rendezVous.add(r);
  }
  return jours.values.toList()..sort((a, b) => a.jour.compareTo(b.jour));
});

/// Agenda indexé par jour sur un mois donné (pour la vue calendrier mensuel).
final agendaMoisProvider =
    FutureProvider.family<Map<DateTime, JourneeAgenda>, DateTime>((ref, mois) async {
  final debut = DateTime(mois.year, mois.month, 1);
  final fin = DateTime(mois.year, mois.month + 1, 0);
  final livraisons = await ref.watch(commandeRepositoryProvider).livraisonsEntre(debut, fin);
  final rdvs = await ref.watch(rdvRepositoryProvider).entre(debut, fin.add(const Duration(days: 1)));
  final jours = <DateTime, JourneeAgenda>{};
  for (final c in livraisons) {
    jours.putIfAbsent(jour(c.dateRdv), () => JourneeAgenda(jour(c.dateRdv))).livraisons.add(c);
  }
  for (final r in rdvs) {
    jours.putIfAbsent(jour(r.dateHeure), () => JourneeAgenda(jour(r.dateHeure))).rendezVous.add(r);
  }
  return jours;
});

// ---------------------------------------------------------------- Rafraîchissement

/// À appeler après toute écriture sur un client ou ses mesures.
void rafraichirClients(WidgetRef ref, [int? clientId]) {
  ref.invalidate(clientsProvider);
  ref.invalidate(commandeProvider); // la fiche commande affiche son nom et son téléphone
  if (clientId != null) {
    ref.invalidate(clientProvider(clientId));
    ref.invalidate(historiqueMesuresProvider(clientId));
    ref.invalidate(rdvsClientProvider(clientId));
  }
  replanifierRappels(ref); // le nom du client figure dans les rappels
}

/// À appeler après toute écriture sur une commande ou un rendez-vous.
void rafraichirCommandes(WidgetRef ref) {
  ref.invalidate(commandesProvider);
  ref.invalidate(commandeProvider);
  ref.invalidate(paiementsProvider);
  ref.invalidate(commandesClientProvider);
  ref.invalidate(rdvsClientProvider);
  ref.invalidate(suiviClientsProvider);
  ref.invalidate(activiteProvider);
  ref.invalidate(financesProvider);
  ref.invalidate(agendaProvider);
  ref.invalidate(agendaMoisProvider);
  replanifierRappels(ref);
}

void rafraichirModeles(WidgetRef ref) => ref.invalidate(modelesProvider);

void rafraichirParametres(WidgetRef ref) {
  ref.invalidate(parametresProvider);
  ref.invalidate(periodesProvider);
  ref.invalidate(tousChampsMesureProvider);
  ref.invalidate(champsMesureProvider);
  replanifierRappels(ref);
}
