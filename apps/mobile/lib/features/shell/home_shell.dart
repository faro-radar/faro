import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../../design_system/components.dart';
import '../../design_system/liquid_glass.dart';
import '../../design_system/tokens.dart';
import '../../motion/morphing_capture_overlay.dart';
import '../../motion/motion_scope.dart';
import '../../motion/motion_tokens.dart';
import '../capture/capture_sheet.dart';

/// Tab scaffold: a floating Liquid Glass tab bar and the morphing + orb.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  final MorphingCaptureController _capture = MorphingCaptureController();
  static const double _dockHeight = 64;
  static const double _fabSize = 58;

  static const _tabs = [
    (LucideIcons.radar, 'Radar'),
    (LucideIcons.walletCards, 'Archivio'),
    (LucideIcons.chartColumn, 'Spese'),
    (LucideIcons.settings2, 'Impostazioni'),
  ];

  @override
  void dispose() {
    _capture.dispose();
    super.dispose();
  }

  Rect _fabRect(Size size) {
    final bottom = MediaQuery.paddingOf(context).bottom + FaroSpace.x3;
    final top = size.height - bottom - _dockHeight + (_dockHeight - _fabSize) / 2;
    return Rect.fromLTWH(size.width - FaroSpace.x4 - _fabSize, top, _fabSize, _fabSize);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return PopScope(
      canPop: !_capture.isOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _capture.close();
      },
      child: Scaffold(
        extendBody: true,
        body: Stack(
          children: [
            widget.shell,
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: BottomFade(height: bottom + _dockHeight + FaroSpace.x10),
            ),
            // iOS-style floating tab bar in Liquid Glass, with the + orb beside it.
            Positioned(
              left: FaroSpace.x4,
              right: FaroSpace.x4 + _fabSize + FaroSpace.x3,
              bottom: bottom + FaroSpace.x3,
              height: _dockHeight,
              // Opaque to touches: a tap between two tabs must never reach the
              // card scrolling underneath the glass.
              child: Listener(
                behavior: HitTestBehavior.opaque,
                child: LiquidGlass(
                  child: GlassTabBar(
                    currentIndex: widget.shell.currentIndex,
                    tabs: _tabs,
                    onSelect: (index) {
                      final again = index == widget.shell.currentIndex;
                      if (!again) Haptics.selection(context);
                      widget.shell.goBranch(index, initialLocation: again);
                    },
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: MorphingCaptureOverlay(
                controller: _capture,
                fabRect: _fabRect,
                sheetBuilder: (context) => CaptureSheet(onClose: _capture.close),
              ),
            ),
            Positioned(
              right: FaroSpace.x4,
              bottom: bottom + FaroSpace.x3 + (_dockHeight - _fabSize) / 2,
              child: ListenableBuilder(
                listenable: _capture,
                builder: (context, _) => AnimatedOpacity(
                  duration: FaroMotion.fast,
                  opacity: _capture.isOpen ? 0 : 1,
                  child: IgnorePointer(ignoring: _capture.isOpen, child: CaptureFab(controller: _capture, size: _fabSize)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tab bar with a glass selection lens that glides between the tabs on a
/// spring, stretches with its speed like a drop of liquid, and swells while a
/// finger is down. Labels always visible, as on iOS.
class GlassTabBar extends StatefulWidget {
  const GlassTabBar({super.key, required this.currentIndex, required this.tabs, required this.onSelect});

  final int currentIndex;
  final List<(IconData, String)> tabs;
  final ValueChanged<int> onSelect;

  @override
  State<GlassTabBar> createState() => _GlassTabBarState();
}

class _GlassTabBarState extends State<GlassTabBar> with TickerProviderStateMixin {
  late final AnimationController _position = AnimationController.unbounded(vsync: this, value: widget.currentIndex.toDouble());
  late final AnimationController _press = AnimationController(vsync: this, duration: FaroMotion.fast);

  @override
  void didUpdateWidget(GlassTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex) _glideTo(widget.currentIndex);
  }

  void _glideTo(int index) {
    if (MotionScope.reduceMotion(context)) {
      _position.value = index.toDouble();
      return;
    }
    // Interruptible: the spring starts from where the lens is, at its speed.
    _position.animateWith(SpringSimulation(FaroMotion.snappy, _position.value, index.toDouble(), _position.velocity));
  }

  void _setPressed(bool down) {
    if (MotionScope.reduceMotion(context)) return;
    down ? _press.forward() : _press.animateBack(0, curve: Curves.easeOutBack);
  }

  @override
  void dispose() {
    _position.dispose();
    _press.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final count = widget.tabs.length;
    return LayoutBuilder(
      builder: (context, constraints) {
        final slot = constraints.maxWidth / count;
        return Stack(
          children: [
            AnimatedBuilder(
              animation: Listenable.merge([_position, _press]),
              builder: (context, _) {
                final stretch = (1 + (_position.velocity.abs() / 40).clamp(0.0, 0.35)) * (1 + 0.06 * _press.value);
                final width = (slot - 8) * stretch;
                final centre = slot * (_position.value + 0.5);
                return Positioned(
                  left: centre - width / 2,
                  top: 6 - 2 * _press.value,
                  bottom: 6 - 2 * _press.value,
                  width: width,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        color: palette.beacon.withValues(alpha: palette.isDark ? 0.22 : 0.14),
                        border: Border.all(color: Colors.white.withValues(alpha: palette.isDark ? 0.25 : 0.7)),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.white.withValues(alpha: palette.isDark ? 0.16 : 0.55), Colors.white.withValues(alpha: 0)],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            Row(
              children: [
                for (var i = 0; i < count; i++)
                  Expanded(
                    child: _TabItem(
                      icon: widget.tabs[i].$1,
                      label: widget.tabs[i].$2,
                      selected: widget.currentIndex == i,
                      onTap: () => widget.onSelect(i),
                      onPress: _setPressed,
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({required this.icon, required this.label, required this.selected, required this.onTap, required this.onPress});

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final ValueChanged<bool> onPress;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final color = selected ? palette.ink(palette.beacon) : palette.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => onPress(true),
        onTapUp: (_) => onPress(false),
        onTapCancel: () => onPress(false),
        onTap: onTap,
        child: SizedBox(
          height: double.infinity,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedScale(
                duration: FaroMotion.normal,
                curve: Curves.easeOutBack,
                scale: selected ? 1.06 : 1,
                child: Icon(icon, size: 21, color: color),
              ),
              const SizedBox(height: 3),
              AnimatedDefaultTextStyle(
                duration: FaroMotion.fast,
                style: TextStyle(
                  fontFamily: 'PlusJakartaSans',
                  // 11 pt bold: thin strokes at 10 pt never reach their full colour.
                  fontSize: 11,
                  height: 1.1,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
                  color: color,
                ),
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, softWrap: false)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
