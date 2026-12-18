import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// The Frutiger Aero sky painted once behind every route: a vertical sky
/// gradient, a soft sun glow, a few out-of-focus light bubbles and a calm
/// aqua swell at the horizon. Static, so it costs one raster per size.
class AeroSky extends StatelessWidget {
  const AeroSky({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return RepaintBoundary(
      child: CustomPaint(painter: AeroSkyPainter(palette), size: Size.infinite, isComplex: true),
    );
  }
}

class AeroSkyPainter extends CustomPainter {
  AeroSkyPainter(this.palette);

  final FaroPalette palette;

  /// Widget tests only: Flutter's contrast guideline compares the two most
  /// frequent colours around a label, which a gradient defeats. With this set
  /// the sky is one flat colour, its least favourable stop for text, while
  /// test/a11y checks every stop of the real gradient against the text tokens.
  @visibleForTesting
  static bool debugWorstCaseFlat = false;

  /// The sky stop with the least contrast against [FaroPalette.textSecondary].
  static Color worstStop(FaroPalette palette) => palette.isDark ? palette.skyBottom : palette.skyTop;

  /// Bubble layout as fractions of the canvas (x, y, radius of the width).
  static const List<(double, double, double)> _bubbles = [
    (0.86, 0.10, 0.22),
    (0.12, 0.30, 0.10),
    (0.70, 0.42, 0.06),
    (0.24, 0.64, 0.16),
    (0.92, 0.70, 0.09),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (debugWorstCaseFlat) {
      canvas.drawRect(rect, Paint()..color = worstStop(palette));
      return;
    }
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [palette.skyTop, palette.skyMid, palette.skyBottom],
          stops: const [0, 0.55, 1],
        ).createShader(rect),
    );

    // Sun (day) or moon haze (night), top right.
    final sun = Offset(size.width * 0.82, size.height * 0.04);
    final sunRadius = size.longestSide * 0.55;
    canvas.drawCircle(
      sun,
      sunRadius,
      Paint()
        ..shader = RadialGradient(colors: [
          Colors.white.withValues(alpha: palette.isDark ? 0.10 : 0.55),
          Colors.white.withValues(alpha: 0),
        ]).createShader(Rect.fromCircle(center: sun, radius: sunRadius)),
    );

    // Aurora ribbon at night, a faint green meadow light by day.
    final ribbon = Rect.fromLTWH(-size.width * 0.2, size.height * 0.58, size.width * 1.4, size.height * 0.5);
    canvas.drawOval(
      ribbon,
      Paint()
        ..shader = RadialGradient(colors: [
          (palette.isDark ? const Color(0xFF2FD6B5) : const Color(0xFF9BE27A)).withValues(alpha: palette.isDark ? 0.16 : 0.22),
          Colors.transparent,
        ]).createShader(ribbon),
    );

    for (final (x, y, r) in _bubbles) {
      final centre = Offset(size.width * x, size.height * y);
      final radius = size.width * r;
      final bounds = Rect.fromCircle(center: centre, radius: radius);
      canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.35, -0.4),
            colors: [
              Colors.white.withValues(alpha: palette.isDark ? 0.07 : 0.34),
              Colors.white.withValues(alpha: palette.isDark ? 0.02 : 0.08),
              Colors.white.withValues(alpha: 0),
            ],
            stops: const [0, 0.7, 1],
          ).createShader(bounds),
      );
      canvas.drawCircle(
        centre,
        radius * 0.96,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = Colors.white.withValues(alpha: palette.isDark ? 0.06 : 0.28),
      );
    }

    // Two soft swells at the horizon.
    for (final (offset, alpha) in const [(0.86, 0.10), (0.91, 0.14)]) {
      final top = size.height * offset;
      final path = Path()..moveTo(0, top);
      for (var x = 0.0; x <= size.width; x += 8) {
        path.lineTo(x, top + math.sin(x / size.width * math.pi * 2 + offset * 9) * size.height * 0.012);
      }
      path
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = palette.beacon.withValues(alpha: palette.isDark ? alpha * 0.8 : alpha * 0.6));
    }
  }

  @override
  bool shouldRepaint(AeroSkyPainter oldDelegate) => oldDelegate.palette != palette;
}

/// The glossy "gel" look of Aero controls: a vertical gradient with a white
/// highlight on the upper half and a bright inner rim.
abstract final class AeroGel {
  /// Fill gradient for a solid control of colour [base]. The highlight stays
  /// within [FaroPalette.glossAlpha], which the contrast tests account for.
  static Gradient fill(FaroPalette palette, Color base) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0, 0.48, 0.5, 1],
        colors: [
          Color.alphaBlend(Colors.white.withValues(alpha: palette.glossAlpha), base),
          Color.alphaBlend(Colors.white.withValues(alpha: palette.glossAlpha * 0.55), base),
          base,
          Color.lerp(base, Colors.black, 0.06)!,
        ],
      );

  /// Glass sheen: white at the top fading out by the middle.
  static Gradient sheen(FaroPalette palette) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.center,
        colors: [
          Colors.white.withValues(alpha: palette.isDark ? 0.10 : 0.55),
          Colors.white.withValues(alpha: 0),
        ],
      );

  static List<BoxShadow> shadow(FaroPalette palette, {double lift = 1}) => [
        BoxShadow(color: palette.shadow, blurRadius: 18 * lift, offset: Offset(0, 6 * lift)),
      ];
}
