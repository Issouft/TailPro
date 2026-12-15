import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Motifs d'arrière-plan sélectionnables dans les Paramètres (identiques à MobM).
enum AppBackgroundPattern {
  none(id: 'none', label: 'Uni'),
  fasoDiamonds(id: 'faso_diamonds', label: 'Losanges Faso'),
  softDots(id: 'soft_dots', label: 'Points'),
  fintechGrid(id: 'fintech_grid', label: 'Grille'),
  sahelWaves(id: 'sahel_waves', label: 'Ondes');

  const AppBackgroundPattern({required this.id, required this.label});

  final String id;
  final String label;

  static AppBackgroundPattern fromId(String? id) {
    return AppBackgroundPattern.values.firstWhere(
      (p) => p.id == id,
      orElse: () => AppBackgroundPattern.fasoDiamonds,
    );
  }
}

/// Conteneur global qui peint la couleur de fond du thème + le motif choisi
/// derrière tous les écrans (les Scaffolds utilisent un fond transparent).
class PatternedBackground extends StatelessWidget {
  const PatternedBackground({
    super.key,
    required this.preset,
    required this.pattern,
    required this.child,
  });

  final AppThemePreset preset;
  final AppBackgroundPattern pattern;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: preset.background,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (pattern != AppBackgroundPattern.none)
            IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: BackgroundPatternPainter(
                    pattern: pattern,
                    color: preset.primary,
                    isDark: preset.brightness == Brightness.dark,
                  ),
                ),
              ),
            ),
          child,
        ],
      ),
    );
  }
}

/// Painter vectoriel ultra-léger (basse opacité pour garder un contraste AA/AAA).
class BackgroundPatternPainter extends CustomPainter {
  const BackgroundPatternPainter({
    required this.pattern,
    required this.color,
    required this.isDark,
  });

  final AppBackgroundPattern pattern;
  final Color color;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    if (pattern == AppBackgroundPattern.none) return;

    final strokeColor = color.withValues(alpha: isDark ? 0.08 : 0.09);
    final fillColor = color.withValues(alpha: isDark ? 0.05 : 0.06);

    switch (pattern) {
      case AppBackgroundPattern.none:
        return;
      case AppBackgroundPattern.fasoDiamonds:
        _paintFasoDiamonds(canvas, size, strokeColor, fillColor);
      case AppBackgroundPattern.softDots:
        _paintSoftDots(canvas, size, strokeColor);
      case AppBackgroundPattern.fintechGrid:
        _paintFintechGrid(canvas, size, strokeColor);
      case AppBackgroundPattern.sahelWaves:
        _paintSahelWaves(canvas, size, strokeColor);
    }
  }

  void _paintFasoDiamonds(
    Canvas canvas,
    Size size,
    Color strokeColor,
    Color fillColor,
  ) {
    final strokePaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    final accentPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;

    const step = 44.0;
    const half = step / 2;

    for (double y = -step; y < size.height + step; y += step) {
      for (double x = -step; x < size.width + step; x += step) {
        final diamond = Path()
          ..moveTo(x + half, y)
          ..lineTo(x + step, y + half)
          ..lineTo(x + half, y + step)
          ..lineTo(x, y + half)
          ..close();
        canvas.drawPath(diamond, strokePaint);

        // Petit losange central façon tissage Faso Dan Fani
        final inner = Path()
          ..moveTo(x + half, y + half - 5)
          ..lineTo(x + half + 5, y + half)
          ..lineTo(x + half, y + half + 5)
          ..lineTo(x + half - 5, y + half)
          ..close();
        canvas.drawPath(inner, accentPaint);
      }
    }
  }

  void _paintSoftDots(Canvas canvas, Size size, Color dotColor) {
    final paint = Paint()
      ..color = dotColor
      ..style = PaintingStyle.fill;

    const spacing = 26.0;
    for (double y = 12; y < size.height; y += spacing) {
      for (double x = 12; x < size.width; x += spacing) {
        canvas.drawCircle(Offset(x, y), 1.7, paint);
      }
    }
  }

  void _paintFintechGrid(Canvas canvas, Size size, Color lineColor) {
    final paint = Paint()
      ..color = lineColor
      ..strokeWidth = 0.9;

    const step = 36.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  void _paintSahelWaves(Canvas canvas, Size size, Color waveColor) {
    final paint = Paint()
      ..color = waveColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;

    const rowGap = 38.0;
    const amplitude = 8.0;
    const wavelength = 76.0;

    for (double baseY = 16; baseY < size.height + rowGap; baseY += rowGap) {
      final path = Path()..moveTo(0, baseY);
      for (double x = 0; x <= size.width; x += 6) {
        final y = baseY + math.sin((x / wavelength) * 2 * math.pi) * amplitude;
        path.lineTo(x, y);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant BackgroundPatternPainter oldDelegate) {
    return oldDelegate.pattern != pattern ||
        oldDelegate.color != color ||
        oldDelegate.isDark != isDark;
  }
}
