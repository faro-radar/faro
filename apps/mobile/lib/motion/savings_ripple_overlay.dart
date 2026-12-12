import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../design_system/tokens.dart';
import 'motion_scope.dart';
import 'shader_programs.dart';

/// Plays the `savings_ripple.frag` overlay once from [origin] (ignores
/// pointer events) together with a heavy haptic.
class SavingsRippleOverlay {
  SavingsRippleOverlay._();

  static Future<void> play(BuildContext context, {required Offset origin}) async {
    Haptics.heavy(context);
    if (MotionScope.reduceMotion(context)) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final program = await FaroShaders.load(FaroShaderAssets.savingsRipple);
    if (!overlay.mounted) return;
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => _RippleLayer(
        program: program,
        origin: origin,
        onDone: () => entry.remove(),
      ),
    );
    overlay.insert(entry);
  }
}

class _RippleLayer extends StatefulWidget {
  const _RippleLayer({required this.program, required this.origin, required this.onDone});

  final ui.FragmentProgram program;
  final Offset origin;
  final VoidCallback onDone;

  @override
  State<_RippleLayer> createState() => _RippleLayerState();
}

class _RippleLayerState extends State<_RippleLayer> with SingleTickerProviderStateMixin {
  late final AnimationController _progress = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..forward().whenComplete(() {
      if (mounted) widget.onDone();
    });
  late final ui.FragmentShader _shader = widget.program.fragmentShader();

  @override
  void dispose() {
    _progress.dispose();
    _shader.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _RipplePainter(
            shader: _shader,
            progress: _progress,
            origin: widget.origin,
            gold: palette.beaconGold,
            emerald: palette.statusCalm,
          ),
        ),
      ),
    );
  }
}

class _RipplePainter extends CustomPainter {
  _RipplePainter({
    required this.shader,
    required this.progress,
    required this.origin,
    required this.gold,
    required this.emerald,
  }) : super(repaint: progress);

  final ui.FragmentShader shader;
  final Animation<double> progress;
  final Offset origin;
  final Color gold;
  final Color emerald;

  @override
  void paint(Canvas canvas, Size size) {
    SavingsRippleUniforms.apply(
      shader,
      size: size,
      progress: progress.value,
      origin: origin,
      gold: gold,
      emerald: emerald,
    );
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_RipplePainter oldDelegate) => false;
}
