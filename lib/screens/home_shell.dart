import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import 'accueil_screen.dart';
import 'agenda/agenda_screen.dart';
import 'clients/client_list_screen.dart';
import 'commandes/commande_list_screen.dart';
import 'modeles/modele_list_screen.dart';

/// Barre du bas à cinq onglets (cahier des charges, §8).
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _index = 0;

  /// Au retour dans l'appli, les rappels sont recalculés : la fenêtre de
  /// 14 jours avance et les retards du jour sont à jour.
  late final AppLifecycleListener _cycle;

  @override
  void initState() {
    super.initState();
    _cycle = AppLifecycleListener(onResume: () => replanifierRappels(ref));
    _demarrerRappels();
  }

  Future<void> _demarrerRappels() async {
    try {
      final p = await ref.read(parametresRepositoryProvider).lire();
      // Android 13+ : la fenêtre d'autorisation ne s'affiche que si l'utilisateur
      // n'a pas encore répondu (le système cesse de la proposer après deux refus).
      if (p.notifActives) await ref.read(notificateurProvider).demanderAutorisation();
    } catch (e) {
      debugPrint('Autorisation des notifications : $e');
    }
    if (mounted) replanifierRappels(ref);
  }

  @override
  void dispose() {
    _cycle.dispose();
    super.dispose();
  }

  void _allerA(int i) => setState(() => _index = i);

  @override
  Widget build(BuildContext context) {
    final pages = [
      AccueilScreen(allerA: _allerA),
      const ClientListScreen(),
      const CommandeListScreen(),
      const AgendaScreen(),
      const ModeleListScreen(),
    ];
    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _allerA,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Accueil'),
          NavigationDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: 'Clients'),
          NavigationDestination(icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt_long), label: 'Commandes'),
          NavigationDestination(icon: Icon(Icons.calendar_month_outlined), selectedIcon: Icon(Icons.calendar_month), label: 'Agenda'),
          NavigationDestination(icon: Icon(Icons.checkroom_outlined), selectedIcon: Icon(Icons.checkroom), label: 'Modèles'),
        ],
      ),
    );
  }
}
