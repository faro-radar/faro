import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../design_system/tokens.dart';
import 'motion_scope.dart';
import 'shader_programs.dart';

/// Anodized card surface with the `foil_sheen.frag` specular sheen, driven by
/// scroll offset or horizontal drag through [tilt] (no widget rebuilds).
class FoilCardSurface extends StatefulWidget {
  const FoilCardSurface({
    super.key,
    required this.child,
    required this.accent,
    this.tilt,
    this.borderRadius = FaroRadius.card,
    this.padding = const EdgeInsets.all(FaroRadius.cardPadding),
    this.elevated = true,
  });

  final Widget child;
  final Color accent;
  final ValueListenable<double>? tilt;
  final double borderRadius;
  final EdgeInsets padding;
  final bool elevated;

  @override
  State<FoilCardSurface> createState() => _FoilCardSurfaceState();
}

class _FoilCardSurfaceState extends State<FoilCardSurface> {
  final ValueNotifier<double> _dragTilt = ValueNotifier(0);
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    final program = FaroShaders.cached(FaroShaderAssets.foilSheen);
    if (program != null) {
      _shader = program.fragmentShader();
    } else {
      FaroShaders.load(FaroShaderAssets.foilSheen).then((p) {
        if (mounted) setState(() => _shader = p.fragmentShader());
      });
    }
  }

  @override
  void dispose() {
    _dragTilt.dispose();
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final radius = BorderRadius.circular(widget.borderRadius);
    final tilt = widget.tilt ?? _dragTilt;
    final reduce = MotionScope.reduceMotion(context);
    final base = Color.alphaBlend(widget.accent.withValues(alpha: palette.isDark ? 0.10 : 0.07), palette.bgElevated1);
    return Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [base, palette.bgElevated1],
        ),
        border: Border.all(color: palette.borderHairline),
        boxShadow: widget.elevated
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: palette.isDark ? 0.45 : 0.08),
                  blurRadius: 24,
                  offset: const Offset(0, 12),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          children: [
            // Top specular hairline.
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: Container(height: 1, color: palette.borderTopSpecular),
            ),
            // The sheen lives in the material, under the text: it never lowers
            // the contrast of what is printed on the card.
            if (_shader != null && !reduce)
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _FoilPainter(
                        shader: _shader!,
                        tilt: tilt,
                        maxAlpha: palette.foilMaxAlpha,
                        tint: palette.isDark ? const Color(0xFFFFF6E0) : Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            Padding(padding: widget.padding, child: widget.child),
          ],
        ),
      ),
    );
  }
}

class _FoilPainter extends CustomPainter {
  _FoilPainter({required this.shader, required this.tilt, required this.maxAlpha, required this.tint})
      : super(repaint: tilt);

  final ui.FragmentShader shader;
  final ValueListenable<double> tilt;
  final double maxAlpha;
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    FoilSheenUniforms.apply(shader, size: size, tilt: tilt.value, maxAlpha: maxAlpha, tint: tint);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_FoilPainter oldDelegate) =>
      oldDelegate.maxAlpha != maxAlpha || oldDelegate.tint != tint || oldDelegate.shader != shader;
}
