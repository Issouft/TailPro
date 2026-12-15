import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tail_pro/core/database.dart';
import 'package:tail_pro/core/theme/app_theme.dart';
import 'package:tail_pro/core/theme/background_pattern.dart';
import 'package:tail_pro/repositories/parametres_repository.dart';

void main() {
  test('résolution des presets de thème et motifs MobM', () {
    expect(AppThemePreset.fromId('midnight_dark'), AppThemePreset.midnightDark);
    expect(AppThemePreset.fromId('emerald_pro'), AppThemePreset.emeraldPro);
    expect(AppThemePreset.fromId('sahel_warm'), AppThemePreset.sahelWarm);
    expect(AppThemePreset.fromId('inconnu'), AppThemePreset.daylightLight);

    expect(AppBackgroundPattern.fromId('none'), AppBackgroundPattern.none);
    expect(AppBackgroundPattern.fromId('soft_dots'), AppBackgroundPattern.softDots);
    expect(AppBackgroundPattern.fromId('fintech_grid'), AppBackgroundPattern.fintechGrid);
    expect(AppBackgroundPattern.fromId('sahel_waves'), AppBackgroundPattern.sahelWaves);
    expect(AppBackgroundPattern.fromId('inconnu'), AppBackgroundPattern.fasoDiamonds);

    for (final preset in AppThemePreset.values) {
      final theme = AppTheme.fromPreset(preset);
      expect(theme.brightness, preset.brightness);
      expect(theme.scaffoldBackgroundColor, Colors.transparent);
      expect(theme.extension<TailProPalette>(), isNotNull);
    }
  });

  test('persistance SQLite v9 du thème et du motif dans parametres', () async {
    sqfliteFfiInit();
    final base = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    final repo = ParametresRepository(base.db);

    final defaut = await repo.lire();
    expect(defaut.themePreset, AppThemePreset.daylightLight);
    expect(defaut.motif, AppBackgroundPattern.fasoDiamonds);

    await repo.enregistrerApparence(
      themeId: AppThemePreset.emeraldPro.id,
      motifId: AppBackgroundPattern.sahelWaves.id,
    );
    final modifie = await repo.lire();
    expect(modifie.themePreset, AppThemePreset.emeraldPro);
    expect(modifie.motif, AppBackgroundPattern.sahelWaves);

    // Enregistrer les autres paramètres ne doit pas écraser le thème/motif.
    await repo.enregistrer(modifie.copyWith(nomAtelier: 'Atelier Faso'));
    final relu = await repo.lire();
    expect(relu.nomAtelier, 'Atelier Faso');
    expect(relu.themePreset, AppThemePreset.emeraldPro);
    expect(relu.motif, AppBackgroundPattern.sahelWaves);

    await base.close();
  });
}
