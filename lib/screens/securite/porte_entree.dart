import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/membre_atelier.dart';
import '../../models/utilisateur.dart';
import '../../providers.dart';
import '../auth/bienvenue_screen.dart';
import '../auth/connexion_screen.dart';
import '../auth/onboarding_atelier_screen.dart';
import '../home_shell.dart';
import 'ecran_verrou.dart';

/// Premier écran de l'appli.
///
/// Sans code PIN administrateur, l'appli s'ouvre directement sur le compte
/// administrateur, comme avant. Avec un code PIN, il faut le taper à l'ouverture,
/// puis à nouveau après quelques minutes passées hors de l'appli.
class PorteEntree extends ConsumerStatefulWidget {
  const PorteEntree({super.key});

  @override
  ConsumerState<PorteEntree> createState() => _PorteEntreeState();
}

class _PorteEntreeState extends ConsumerState<PorteEntree> {
  late final AppLifecycleListener _cycle;

  /// Moment où l'appli a quitté l'écran (null : elle est affichée).
  DateTime? _sortie;
  String? _motifRevocation;
  bool _revocationEnCours = false;
  bool _membreDejaVuActif = false;

  @override
  void initState() {
    super.initState();
    _cycle = AppLifecycleListener(
      onHide: () => _sortie ??= DateTime.now(),
      onShow: _retour,
    );
  }

  @override
  void dispose() {
    _cycle.dispose();
    super.dispose();
  }

  Future<void> _retour() async {
    final sortie = _sortie;
    _sortie = null;
    if (sortie == null || ref.read(sessionProvider) == null) return;
    final minutes = (await ref.read(parametresRepositoryProvider).lire()).verrouMinutes;
    if (DateTime.now().difference(sortie) < Duration(minutes: minutes)) return;
    if (!verrouActif(await ref.read(utilisateurRepositoryProvider).liste())) return;
    if (mounted) await verrouiller(context, ref);
  }

  Future<void> _gererRevocation() async {
    if (_revocationEnCours) return;
    _revocationEnCours = true;
    try {
      await ref.read(databaseProvider).viderDonneesAtelier();
      await ref.read(etatSynchroRepositoryProvider).detacherAtelier();
      ref.invalidate(etatSynchroLocalProvider);
      if (mounted) {
        setState(() {
          _membreDejaVuActif = false;
          _motifRevocation =
              'Votre accès à cet atelier a été révoqué par le chef d\'atelier.';
        });
      }
    } finally {
      _revocationEnCours = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cloudActif = ref.watch(cloudAuthActiveProvider);
    if (cloudActif) {
      // Écoute les mises à jour de permissions et la révocation en temps réel.
      ref.listen<AsyncValue<MembreAtelier?>>(monMembreStreamProvider, (_, next) {
        next.whenData((membre) {
          final etat = ref.read(etatSynchroLocalProvider).value;
          if (etat == null || !etat.estRattache) return;
          if (membre != null) {
            _membreDejaVuActif = true;
            if (membre.permissions != etat.permissions || membre.rolePreset != etat.rolePreset) {
              ref
                  .read(etatSynchroRepositoryProvider)
                  .majPermissions(membre.rolePreset, membre.permissions);
            }
          } else if (_membreDejaVuActif) {
            _gererRevocation();
          }
        });
      });

      final auth = ref.watch(authStateProvider);
      return auth.when(
        loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
        error: (e, _) => Scaffold(body: Center(child: Text('Erreur de connexion : $e'))),
        data: (compte) {
          final etatLocal = ref.watch(etatSynchroLocalProvider);
          return etatLocal.when(
            loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
            error: (e, _) => Scaffold(body: Center(child: Text('Erreur : $e'))),
            data: (etat) {
              if (compte == null) {
                if (!etat.bienvenueVue) {
                  return BienvenueScreen(
                    onTermine: () async {
                      await ref.read(etatSynchroRepositoryProvider).marquerBienvenueVue();
                      ref.invalidate(etatSynchroLocalProvider);
                    },
                  );
                }
                return const ConnexionScreen();
              }
              final bonCompte = etat.estRattache && etat.userUid == compte.uid;
              if (!bonCompte) {
                return OnboardingAtelierScreen(
                  compte: compte,
                  motifDeconnexion: _motifRevocation,
                );
              }
              return _porteVerrouLocal();
            },
          );
        },
      );
    }

    return _porteVerrouLocal();
  }

  Widget _porteVerrouLocal() {
    if (ref.watch(sessionProvider) != null) return const HomeShell();
    return ref.watch(utilisateursProvider).when(
          loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (e, _) => Scaffold(body: Center(child: Text('Erreur : $e'))),
          data: (liste) {
            if (!verrouActif(liste)) {
              // Pas de code PIN : on entre directement comme administrateur.
              final admin = liste.where((u) => u.estAdmin).firstOrNull ??
                  const Utilisateur(nom: 'Administrateur', role: Utilisateur.roleAdmin);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && ref.read(sessionProvider) == null) {
                  ref.read(sessionProvider.notifier).ouvrir(admin);
                }
              });
              return const Scaffold(body: Center(child: CircularProgressIndicator()));
            }
            return EcranVerrou(onOuvert: ref.read(sessionProvider.notifier).ouvrir);
          },
        );
  }
}

bool _verrouAffiche = false;

/// Affiche l'écran du code PIN par-dessus l'appli (retour après une absence,
/// ou « Changer d'utilisateur »). Les écrans ouverts sont gardés si la même
/// personne revient ; pour quelqu'un d'autre, l'appli repart de l'accueil.
Future<void> verrouiller(BuildContext context, WidgetRef ref) async {
  if (_verrouAffiche) return;
  _verrouAffiche = true;
  final navigateur = Navigator.of(context, rootNavigator: true);
  final avant = ref.read(sessionProvider);
  try {
    final u = await navigateur.push<Utilisateur>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (ctx) => EcranVerrou(
        preselection: avant?.id,
        onOuvert: (u) => Navigator.of(ctx).pop(u),
      ),
    ));
    if (u == null) return;
    if (u.id != avant?.id) navigateur.popUntil((r) => r.isFirst);
    ref.read(sessionProvider.notifier).ouvrir(u);
  } finally {
    _verrouAffiche = false;
  }
}
