import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Apple-style Liquid Glass in the Aero palette, for floating controls (tab
/// bar, capture orb, selection lens).
///
/// The page behind is blurred and its colours saturated, as liquid glass
/// gathers light; then a painter adds what makes the material read as a thick
/// lens: a bright specular rim (stronger on top, where the light comes from),
/// a soft inner glow along the edges and a white gloss on the upper half.
///
/// The light refraction of the landing (src/lib/liquidGlass.ts) needs a
/// shader image filter, which Flutter offers on Impeller only and which
/// cannot be verified in `flutter test`: it is left out until it can be
/// checked on a device.
class LiquidGlass extends StatelessWidget {
  const LiquidGlass({
    super.key,
    required this.child,
    this.borderRadius,
    this.blur = 14,
    this.tint,
    this.elevation = 1,
  });

  final Widget child;

  /// `null` makes a stadium (half the height).
  final double? borderRadius;
  final double blur;

  /// Colour mixed into the glass; defaults to white (day) or the night sky.
  final Color? tint;
  final double elevation;

  /// Saturation boost of the backdrop (colour matrix, luminance preserving).
  static const List<double> _saturate = <double>[
    1.38, -0.31, -0.07, 0, 0, //
    -0.09, 1.16, -0.07, 0, 0, //
    -0.09, -0.31, 1.40, 0, 0, //
    0, 0, 0, 1, 0, //
  ];

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.hasBoundedHeight ? constraints.maxHeight : 56.0;
        final radius = borderRadius ?? height / 2;
        final shape = BorderRadius.circular(radius);
        return RepaintBoundary(
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: shape,
              boxShadow: [
                BoxShadow(color: palette.shadow, blurRadius: 24 * elevation, offset: Offset(0, 10 * elevation)),
                BoxShadow(color: palette.shadow.withValues(alpha: palette.shadow.a * 0.5), blurRadius: 4, offset: const Offset(0, 1)),
              ],
            ),
            child: ClipRRect(
              borderRadius: shape,
              child: BackdropFilter(
                filter: ui.ImageFilter.compose(
                  outer: const ui.ColorFilter.matrix(_saturate),
                  inner: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur, tileMode: TileMode.mirror),
                ),
                child: CustomPaint(
                  painter: LiquidGlassPainter(palette: palette, radius: radius, tint: tint),
                  foregroundPainter: LiquidGlassRimPainter(palette: palette, radius: radius),
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Body of the glass: tint and gloss, under the content.
class LiquidGlassPainter extends CustomPainter {
  LiquidGlassPainter({required this.palette, required this.radius, this.tint});

  final FaroPalette palette;
  final double radius;
  final Color? tint;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    final base = tint ?? (palette.isDark ? palette.skyMid : Colors.white);
    // Dense enough for 10 pt labels to hold AA over any content, as iOS does.
    canvas.drawRRect(rrect, Paint()..color = base.withValues(alpha: palette.isDark ? 0.72 : 0.70));
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: palette.isDark ? 0.14 : 0.42),
            Colors.white.withValues(alpha: 0),
            palette.beacon.withValues(alpha: palette.isDark ? 0.10 : 0.06),
          ],
          stops: const [0, 0.55, 1],
        ).createShader(rect),
    );

    // Soft inner glow hugging the edge, under the content so labels keep
    // their contrast.
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(3), Radius.circular((radius - 3).clamp(0, radius))),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4)
        ..color = Colors.white.withValues(alpha: palette.isDark ? 0.10 : 0.30),
    );
  }

  @override
  bool shouldRepaint(LiquidGlassPainter old) => old.palette != palette || old.radius != radius || old.tint != tint;
}

/// The lens edge, over the content: a thin specular rim.
class LiquidGlassRimPainter extends CustomPainter {
  LiquidGlassRimPainter({required this.palette, required this.radius});

  final FaroPalette palette;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // Specular rim: bright on top, fading down the sides, faint at the bottom.
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(0.75), Radius.circular((radius - 0.75).clamp(0, radius))),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: palette.isDark ? 0.55 : 0.95),
            Colors.white.withValues(alpha: palette.isDark ? 0.10 : 0.30),
            Colors.white.withValues(alpha: palette.isDark ? 0.22 : 0.55),
          ],
          stops: const [0, 0.6, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(LiquidGlassRimPainter old) => old.palette != palette || old.radius != radius;
}
