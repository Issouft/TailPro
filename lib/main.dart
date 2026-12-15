import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'core/database.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/background_pattern.dart';
import 'providers.dart';
import 'screens/securite/porte_entree.dart';
import 'services/firebase_backend.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('fr');
  final firebaseActif = await demarrerFirebase();
  final database = await AppDatabase.open();
  runApp(
    TailProRacine(
      database: database,
      surcharges: [
        if (firebaseActif) ...[
          cloudAuthActiveProvider.overrideWithValue(true),
          authServiceProvider.overrideWithValue(FirebaseAuthService()),
          atelierServiceProvider.overrideWithValue(FirebaseAtelierService()),
          syncBackendProvider.overrideWithValue(FirestoreSyncBackend()),
        ],
      ],
    ),
  );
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

class TailProApp extends ConsumerWidget {
  const TailProApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parametres = ref.watch(parametresProvider).value;
    final preset = parametres?.themePreset ?? AppThemePreset.daylightLight;
    final pattern = parametres?.motif ?? AppBackgroundPattern.fasoDiamonds;

    return MaterialApp(
      title: 'Tail Pro',
      debugShowCheckedModeBanner: false,
      locale: const Locale('fr'),
      supportedLocales: const [Locale('fr')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: AppTheme.fromPreset(preset),
      builder: (context, child) => PatternedBackground(
        preset: preset,
        pattern: pattern,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const PorteEntree(),
    );
  }
}
