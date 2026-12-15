import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'core/database.dart';
import 'providers.dart';
import 'screens/securite/porte_entree.dart';
import 'services/atelier_firebase.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('fr');
  await demarrerFirebase();
  final database = await AppDatabase.open();
  runApp(TailProRacine(database: database));
}

/// Tient la base ouverte. Après une restauration, la nouvelle base remplace
/// l'ancienne et toute l'appli repart de zéro (écrans et données en mémoire).
class TailProRacine extends StatefulWidget {
  const TailProRacine({super.key, required this.database, this.surcharges = const []});

  final AppDatabase database;

  /// Pour les tests (faux notificateur…).
  final List<dynamic> surcharges;

  @override
  State<TailProRacine> createState() => _TailProRacineState();
}

class _TailProRacineState extends State<TailProRacine> {
  late AppDatabase _base = widget.database;

  void _remplacer(AppDatabase nouvelle) => setState(() => _base = nouvelle);

  @override
  Widget build(BuildContext context) => ProviderScope(
        key: ObjectKey(_base),
        overrides: [
          databaseProvider.overrideWithValue(_base),
          remplacerBaseProvider.overrideWithValue(_remplacer),
          ...widget.surcharges,
        ],
        child: const TailProApp(),
      );
}

class TailProApp extends StatelessWidget {
  const TailProApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Bleu et blanc : bleu franc pour les boutons et la barre du haut, fonds blancs
    // (et non teintés, comme Material 3 le ferait par défaut).
    const bleu = Color(0xFF1565C0);
    final scheme = ColorScheme.fromSeed(
      seedColor: bleu,
      primary: bleu,
      surface: Colors.white,
    );
    return MaterialApp(
      title: 'Tail Pro',
      debugShowCheckedModeBanner: false,
      locale: const Locale('fr'),
      supportedLocales: const [Locale('fr')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        colorScheme: scheme,
        scaffoldBackgroundColor: Colors.white,
        appBarTheme: AppBarTheme(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: Colors.white,
          indicatorColor: scheme.primaryContainer,
          // Fine ligne pour séparer la barre du bas du contenu blanc.
          shadowColor: Colors.black,
          elevation: 3,
        ),
        floatingActionButtonTheme: FloatingActionButtonThemeData(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          surfaceTintColor: Colors.transparent,
          elevation: 1,
          // Sur fond blanc, une carte blanche a besoin d'un contour.
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: scheme.outlineVariant),
          ),
        ),
        // Gros boutons et champs lisibles (ergonomie : peu de texte, grandes cibles).
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(minimumSize: const Size(64, 52)),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(minimumSize: const Size(64, 52)),
        ),
        inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
      ),
      home: const PorteEntree(),
    );
  }
}
