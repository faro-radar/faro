import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../design_system/aero.dart';
import '../design_system/tokens.dart';
import 'motion_scope.dart';
import 'motion_tokens.dart';

/// Dynamic Island-style morph: the `+` button of the floating dock expands
/// (FaroMotion.fluid spring, Transform + ClipRRect + isolated BackdropFilter)
/// into the Magic Capture sheet while the `+` rotates 45° into `×`.
class MorphingCaptureController extends ChangeNotifier {
  bool _open = false;
  bool get isOpen => _open;

  void open() {
    if (_open) return;
    _open = true;
    notifyListeners();
  }

  void close() {
    if (!_open) return;
    _open = false;
    notifyListeners();
  }

  void toggle() => _open ? close() : open();
}

class MorphingCaptureOverlay extends StatefulWidget {
  const MorphingCaptureOverlay({
    super.key,
    required this.controller,
    required this.fabRect,
    required this.sheetBuilder,
  });

  final MorphingCaptureController controller;

  /// Where the FAB sits (in this widget's coordinates) when closed.
  final Rect Function(Size size) fabRect;
  final WidgetBuilder sheetBuilder;

  @override
  State<MorphingCaptureOverlay> createState() => _MorphingCaptureOverlayState();
}

class _MorphingCaptureOverlayState extends State<MorphingCaptureOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _morph = AnimationController.unbounded(vsync: this);

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onToggle);
  }

  @override
  void didUpdateWidget(MorphingCaptureOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onToggle);
      widget.controller.addListener(_onToggle);
    }
  }

  void _onToggle() {
    final target = widget.controller.isOpen ? 1.0 : 0.0;
    if (widget.controller.isOpen) Haptics.medium(context);
    if (MotionScope.reduceMotion(context)) {
      _morph.value = target;
    } else {
      _morph.animateWith(FaroMotion.spring(FaroMotion.fluid, _morph.value, target, _morph.velocity));
    }
    setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onToggle);
    _morph.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final from = widget.fabRect(size);
        final padding = MediaQuery.paddingOf(context);
        final to = Rect.fromLTRB(
          FaroSpace.x2,
          padding.top + FaroSpace.x10,
          size.width - FaroSpace.x2,
          size.height - padding.bottom - FaroSpace.x2,
        );
        return AnimatedBuilder(
          animation: _morph,
          // Built once and reused by every frame of the spring: the morph only
          // moves and clips the sheet, it never rebuilds it.
          child: RepaintBoundary(
            // Own Material: ink of tiles and chips is painted above the glass.
            child: Material(type: MaterialType.transparency, child: Builder(builder: widget.sheetBuilder)),
          ),
          builder: (context, sheet) {
            final t = _morph.value;
            final visible = t > 0.001 || widget.controller.isOpen;
            if (!visible) return const SizedBox.shrink();
            final rect = Rect.lerp(from, to, t)!;
            final radius = ui.lerpDouble(from.height / 2, FaroRadius.sheet, t.clamp(0.0, 1.0))!;
            final contentOpacity = ((t - 0.55) / 0.45).clamp(0.0, 1.0);
            // Modal for assistive technologies too: the tab underneath is
            // neither reachable nor announced while the sheet is open.
            return BlockSemantics(
              child: Stack(
                children: [
                  // Scrim
                  Positioned.fill(
                    child: Semantics(
                      button: true,
                      label: 'Chiudi Magic Capture',
                      child: GestureDetector(
                        onTap: widget.controller.close,
                        child: ColoredBox(color: Colors.black.withValues(alpha: 0.45 * t.clamp(0.0, 1.0))),
                      ),
                    ),
                  ),
                  Positioned.fromRect(
                    rect: rect,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(radius),
                      child: BackdropFilter(
                        filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            // Glass while it travels, a solid reading surface at rest.
                            color: Color.lerp(palette.bgGlass, palette.bgElevated1.withValues(alpha: 0.95), t.clamp(0.0, 1.0)),
                            border: Border.all(color: palette.borderHairline),
                            borderRadius: BorderRadius.circular(radius),
                          ),
                          child: Opacity(
                            opacity: contentOpacity,
                            child: contentOpacity == 0
                                ? const SizedBox.shrink()
                                : OverflowBox(
                                    alignment: Alignment.topCenter,
                                    minWidth: to.width,
                                    maxWidth: to.width,
                                    minHeight: to.height,
                                    maxHeight: to.height,
                                    child: sheet,
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// The dock button: `+` rotating into `×` with the morph.
class CaptureFab extends StatelessWidget {
  const CaptureFab({super.key, required this.controller, this.size = 58});

  final MorphingCaptureController controller;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return Semantics(
      button: true,
      label: controller.isOpen ? 'Chiudi Magic Capture' : 'Apri Magic Capture',
      child: GestureDetector(
        onTap: controller.toggle,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            // Aero orb: glossy gel with a bright rim.
            gradient: AeroGel.fill(palette, palette.beacon),
            border: Border.all(color: Colors.white.withValues(alpha: palette.isDark ? 0.4 : 0.75), width: 1.5),
            boxShadow: [
              BoxShadow(color: palette.beacon.withValues(alpha: 0.35), blurRadius: 22, offset: const Offset(0, 8)),
            ],
          ),
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) => TweenAnimationBuilder<double>(
              tween: Tween(end: controller.isOpen ? math.pi / 4 : 0),
              duration: MotionScope.reduceMotion(context) ? Duration.zero : FaroMotion.normal,
              curve: Curves.easeOutBack,
              builder: (context, angle, child) => Transform.rotate(angle: angle, child: child),
              child: Icon(LucideIcons.plus, size: 26, color: palette.onBeacon),
            ),
          ),
        ),
      ),
    );
  }
}
