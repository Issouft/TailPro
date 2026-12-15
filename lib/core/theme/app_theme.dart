import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Palette sémantique attachée au `ThemeData` (accessible via `context.palette`).
/// Alignée sur le design system MobM : garantit un contraste AA/AAA sur tous
/// les thèmes (sombres ET clairs).
@immutable
class TailProPalette extends ThemeExtension<TailProPalette> {
  const TailProPalette({
    required this.isDark,
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.border,
    required this.text,
    required this.textSecondary,
    required this.textMuted,
    required this.primary,
    required this.primarySurface,
    required this.success,
    required this.successBg,
    required this.warning,
    required this.warningBg,
    required this.danger,
    required this.dangerBg,
  });

  final bool isDark;
  final Color background;
  final Color surface;
  final Color surfaceElevated;
  final Color border;
  final Color text;
  final Color textSecondary;
  final Color textMuted;
  final Color primary;
  final Color primarySurface;
  final Color success;
  final Color successBg;
  final Color warning;
  final Color warningBg;
  final Color danger;
  final Color dangerBg;

  @override
  TailProPalette copyWith({
    bool? isDark,
    Color? background,
    Color? surface,
    Color? surfaceElevated,
    Color? border,
    Color? text,
    Color? textSecondary,
    Color? textMuted,
    Color? primary,
    Color? primarySurface,
    Color? success,
    Color? successBg,
    Color? warning,
    Color? warningBg,
    Color? danger,
    Color? dangerBg,
  }) {
    return TailProPalette(
      isDark: isDark ?? this.isDark,
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      border: border ?? this.border,
      text: text ?? this.text,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      primary: primary ?? this.primary,
      primarySurface: primarySurface ?? this.primarySurface,
      success: success ?? this.success,
      successBg: successBg ?? this.successBg,
      warning: warning ?? this.warning,
      warningBg: warningBg ?? this.warningBg,
      danger: danger ?? this.danger,
      dangerBg: dangerBg ?? this.dangerBg,
    );
  }

  @override
  TailProPalette lerp(ThemeExtension<TailProPalette>? other, double t) {
    if (other is! TailProPalette) return this;
    return TailProPalette(
      isDark: t < 0.5 ? isDark : other.isDark,
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      border: Color.lerp(border, other.border, t)!,
      text: Color.lerp(text, other.text, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      primarySurface: Color.lerp(primarySurface, other.primarySurface, t)!,
      success: Color.lerp(success, other.success, t)!,
      successBg: Color.lerp(successBg, other.successBg, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningBg: Color.lerp(warningBg, other.warningBg, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerBg: Color.lerp(dangerBg, other.dangerBg, t)!,
    );
  }
}

extension TailProThemeX on BuildContext {
  TailProPalette get palette =>
      Theme.of(this).extension<TailProPalette>() ??
      AppTheme.paletteFor(AppThemePreset.daylightLight);
}

/// Thèmes disponibles dans les Paramètres (identiques aux 4 presets MobM).
enum AppThemePreset {
  midnightDark(
    id: 'midnight_dark',
    label: 'Sombre Nuit',
    subtitle: 'Contraste élevé',
    brightness: Brightness.dark,
    background: Color(0xFF0B0F19),
    surface: Color(0xFF111827),
    surfaceElevated: Color(0xFF1F2937),
    border: Color(0xFF374151),
    primary: Color(0xFF3B82F6),
    text: Color(0xFFF9FAFB),
    textSecondary: Color(0xFF9CA3AF),
  ),
  daylightLight(
    id: 'daylight_light',
    label: 'Clair Soleil',
    subtitle: 'Lisible dehors',
    brightness: Brightness.light,
    background: Color(0xFFF3F6FA),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFEAF0F7),
    border: Color(0xFFD0D9E6),
    primary: Color(0xFF2563EB),
    text: Color(0xFF0F172A),
    textSecondary: Color(0xFF475569),
  ),
  emeraldPro(
    id: 'emerald_pro',
    label: 'Émeraude',
    subtitle: 'Atelier sombre',
    brightness: Brightness.dark,
    background: Color(0xFF071412),
    surface: Color(0xFF0E211D),
    surfaceElevated: Color(0xFF16332D),
    border: Color(0xFF234D44),
    primary: Color(0xFF10B981),
    text: Color(0xFFF0FDF4),
    textSecondary: Color(0xFF94B8AE),
  ),
  sahelWarm(
    id: 'sahel_warm',
    label: 'Sahel Ambre',
    subtitle: 'Clair chaleureux',
    brightness: Brightness.light,
    background: Color(0xFFFFFBF5),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFFEF3E2),
    border: Color(0xFFEAD7BE),
    primary: Color(0xFFEA580C),
    text: Color(0xFF1C1917),
    textSecondary: Color(0xFF57534E),
  );

  const AppThemePreset({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.brightness,
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.border,
    required this.primary,
    required this.text,
    required this.textSecondary,
  });

  final String id;
  final String label;
  final String subtitle;
  final Brightness brightness;
  final Color background;
  final Color surface;
  final Color surfaceElevated;
  final Color border;
  final Color primary;
  final Color text;
  final Color textSecondary;

  static AppThemePreset fromId(String? id) {
    return AppThemePreset.values.firstWhere(
      (preset) => preset.id == id,
      orElse: () => AppThemePreset.daylightLight,
    );
  }
}

abstract final class AppTheme {
  static TailProPalette paletteFor(AppThemePreset preset) {
    final isDark = preset.brightness == Brightness.dark;
    return TailProPalette(
      isDark: isDark,
      background: preset.background,
      surface: preset.surface,
      surfaceElevated: preset.surfaceElevated,
      border: preset.border,
      text: preset.text,
      textSecondary: preset.textSecondary,
      textMuted: isDark ? const Color(0xFF6B7280) : const Color(0xFF64748B),
      primary: preset.primary,
      primarySurface: isDark
          ? preset.primary.withValues(alpha: 0.18)
          : preset.primary.withValues(alpha: 0.12),
      success: isDark ? const Color(0xFF10B981) : const Color(0xFF059669),
      successBg: isDark ? const Color(0xFF064E3B) : const Color(0xFFDCFCE7),
      warning: isDark ? const Color(0xFFF59E0B) : const Color(0xFFD97706),
      warningBg: isDark ? const Color(0xFF78350F) : const Color(0xFFFEF3C7),
      danger: isDark ? const Color(0xFFEF4444) : const Color(0xFFDC2626),
      dangerBg: isDark ? const Color(0xFF7F1D1D) : const Color(0xFFFEE2E2),
    );
  }

  static ThemeData fromPreset(AppThemePreset preset) {
    final isDark = preset.brightness == Brightness.dark;
    final palette = paletteFor(preset);
    final base = isDark
        ? ThemeData.dark(useMaterial3: true)
        : ThemeData.light(useMaterial3: true);

    final textTheme = GoogleFonts.plusJakartaSansTextTheme(base.textTheme).apply(
      bodyColor: palette.text,
      displayColor: palette.text,
    );

    final scheme = ColorScheme(
      brightness: preset.brightness,
      primary: palette.primary,
      onPrimary: Colors.white,
      primaryContainer: palette.primarySurface,
      onPrimaryContainer: isDark ? palette.text : palette.primary,
      secondary: const Color(0xFF06B6D4),
      onSecondary: Colors.white,
      secondaryContainer: palette.surfaceElevated,
      onSecondaryContainer: palette.text,
      error: palette.danger,
      onError: Colors.white,
      errorContainer: palette.dangerBg,
      onErrorContainer: isDark ? const Color(0xFFFECACA) : const Color(0xFF7F1D1D),
      surface: palette.surface,
      onSurface: palette.text,
      surfaceContainerHigh: palette.surfaceElevated,
      surfaceContainerHighest: palette.surfaceElevated,
      outline: palette.border,
      outlineVariant: palette.border,
    );

    return base.copyWith(
      scaffoldBackgroundColor: Colors.transparent,
      textTheme: textTheme,
      extensions: [palette],
      colorScheme: scheme,
      appBarTheme: AppBarTheme(
        backgroundColor: palette.background.withValues(alpha: 0.92),
        foregroundColor: palette.text,
        elevation: 0,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: textTheme.titleMedium?.copyWith(
          fontSize: 18,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
          color: palette.text,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: palette.primarySurface,
        elevation: 3,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? palette.primary : palette.textSecondary,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelSmall?.copyWith(
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? palette.primary : palette.textSecondary,
          );
        }),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: palette.primary,
        foregroundColor: Colors.white,
      ),
      cardTheme: CardThemeData(
        color: palette.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: palette.border),
        ),
      ),
      listTileTheme: ListTileThemeData(
        textColor: palette.text,
        iconColor: palette.textSecondary,
        subtitleTextStyle: textTheme.bodySmall?.copyWith(
          color: palette.textSecondary,
          fontSize: 12,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 52),
          side: BorderSide(color: palette.border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.surfaceElevated,
        labelStyle: TextStyle(
          color: palette.textSecondary,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        hintStyle: TextStyle(color: palette.textMuted, fontSize: 14),
        prefixIconColor: palette.textSecondary,
        suffixIconColor: palette.textSecondary,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.primary, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.danger),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: palette.surfaceElevated,
        selectedColor: palette.primary,
        side: BorderSide(color: palette.border),
        labelStyle: TextStyle(
          color: palette.text,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        secondaryLabelStyle: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.surface,
        titleTextStyle: textTheme.titleMedium?.copyWith(
          color: palette.text,
          fontWeight: FontWeight.w700,
        ),
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: palette.textSecondary,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: palette.border),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: palette.border,
        thickness: 1,
      ),
    );
  }
}
