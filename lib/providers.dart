import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'core/database.dart';
import 'core/format.dart';
import 'models/client.dart';
import 'models/commande.dart';
import 'models/mesure.dart';
import 'models/modele.dart';
import 'models/paiement.dart';
import 'models/parametres.dart';
import 'models/rendez_vous.dart';
import 'models/suivi_client.dart';
import 'models/utilisateur.dart';
import 'repositories/client_repository.dart';
import 'repositories/commande_repository.dart';
import 'repositories/mesure_repository.dart';
import 'repositories/modele_repository.dart';
import 'repositories/parametres_repository.dart';
import 'repositories/rdv_repository.dart';
import 'repositories/utilisateur_repository.dart';
import 'services/atelier_en_ligne.dart';
import 'services/atelier_firebase.dart';
import 'services/date_livraison.dart';
import 'services/notifications.dart';
import 'services/sauvegarde.dart';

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

/// Droits d'administrateur : supprimer, paramètres, sauvegarde, argent.
/// Sans personne connectée, rien n'est permis. Sur le téléphone d'un employé
/// entré dans l'atelier en ligne, personne n'est administrateur.
final estAdminProvider = Provider<bool>((ref) =>
    (ref.watch(sessionProvider)?.estAdmin ?? false) && !ref.watch(telephoneEmployeProvider));

// ---------------------------------------------------------------- Atelier en ligne

/// Surchargé dans les tests par un faux service.
final serviceAtelierProvider = Provider<ServiceAtelier>(
  (ref) => firebasePret ? AtelierFirebase() : const AtelierIndisponible(),
);

/// Ce téléphone est celui d'un employé de l'atelier en ligne (réponse immédiate).
final telephoneEmployeProvider =
    Provider<bool>((ref) => ref.watch(serviceAtelierProvider).telephoneEmploye);

/// Atelier en ligne de ce téléphone (null : aucun).
final atelierProvider = FutureProvider<EtatAtelier?>(
  (ref) => ref.watch(serviceAtelierProvider).etatActuel(),
);

/// À appeler après avoir créé, rejoint ou quitté un atelier.
void rafraichirAtelier(WidgetRef ref) {
  ref.invalidate(atelierProvider);
  ref.invalidate(telephoneEmployeProvider);
}

/// À appeler après toute modification des utilisateurs.
Future<void> rafraichirUtilisateurs(WidgetRef ref) async {
  ref.invalidate(utilisateursProvider);
  final liste = await ref.read(utilisateursProvider.future);
  ref.read(sessionProvider.notifier).actualiser(liste);
}

// ---------------------------------------------------------------- Rappels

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

/// Statut affiché à côté de chaque client dans la liste (clé : id du client).
final suiviClientsProvider = FutureProvider<Map<int, SuiviClient>>(
  (ref) => ref.watch(commandeRepositoryProvider).suiviParClient(DateTime.now()),
);

/// Tableau de bord de l'accueil.
class Activite {
  const Activite({required this.aujourdhui, required this.enRetard, required this.pretes});

  final List<Commande> aujourdhui;
  final List<Commande> enRetard;
  final List<Commande> pretes;
}

final activiteProvider = FutureProvider<Activite>((ref) async {
  final repo = ref.watch(commandeRepositoryProvider);
  final j = jour(DateTime.now());
  return Activite(
    aujourdhui: await repo.livraisonsEntre(j, j),
    enRetard: await repo.enRetard(j),
    pretes: await repo.liste(FiltreCommandes.pretes),
  );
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

// ---------------------------------------------------------------- Rafraîchissement

/// À appeler après toute écriture sur un client ou ses mesures.
void rafraichirClients(WidgetRef ref, [int? clientId]) {
  ref.invalidate(clientsProvider);
  ref.invalidate(commandeProvider); // la fiche commande affiche son nom et son téléphone
  if (clientId != null) {
    ref.invalidate(clientProvider(clientId));
    ref.invalidate(historiqueMesuresProvider(clientId));
  }
  replanifierRappels(ref); // le nom du client figure dans les rappels
}

/// À appeler après toute écriture sur une commande ou un rendez-vous.
void rafraichirCommandes(WidgetRef ref) {
  ref.invalidate(commandesProvider);
  ref.invalidate(commandeProvider);
  ref.invalidate(paiementsProvider);
  ref.invalidate(commandesClientProvider);
  ref.invalidate(suiviClientsProvider);
  ref.invalidate(activiteProvider);
  ref.invalidate(agendaProvider);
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
