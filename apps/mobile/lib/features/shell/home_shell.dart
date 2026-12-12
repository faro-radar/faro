import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../design_system/components.dart';
import '../../design_system/tokens.dart';
import '../../motion/morphing_capture_overlay.dart';
import '../../motion/motion_scope.dart';
import '../../motion/motion_tokens.dart';
import '../capture/capture_sheet.dart';

/// Tab scaffold with the Floating Glassmorphic Dock and the morphing capture FAB.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  final MorphingCaptureController _capture = MorphingCaptureController();
  static const double _dockHeight = 68;
  static const double _fabSize = 58;

  static const _tabs = [
    (LucideIcons.radar, 'Radar'),
    (LucideIcons.walletCards, 'Vault'),
    (LucideIcons.chartColumn, 'Pulse'),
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
    return Rect.fromLTWH((size.width - _fabSize) / 2, top, _fabSize, _fabSize);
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
            Positioned(
              left: FaroSpace.x4,
              right: FaroSpace.x4,
              bottom: bottom + FaroSpace.x3,
              height: _dockHeight,
              // Opaque to touches: a tap between two tabs must never reach the
              // card scrolling underneath the glass.
              child: Listener(
                behavior: HitTestBehavior.opaque,
                child: GlassPanel(
                  borderRadius: FaroRadius.pill,
                  child: Row(
                    children: [
                      for (var i = 0; i < 2; i++) Expanded(child: _DockItem(index: i, shell: widget.shell, icon: _tabs[i].$1, label: _tabs[i].$2)),
                      const SizedBox(width: _fabSize + FaroSpace.x4),
                      for (var i = 2; i < 4; i++) Expanded(child: _DockItem(index: i, shell: widget.shell, icon: _tabs[i].$1, label: _tabs[i].$2)),
                    ],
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
              left: 0,
              right: 0,
              bottom: bottom + FaroSpace.x3 + (_dockHeight - _fabSize) / 2,
              child: Center(
                child: ListenableBuilder(
                  listenable: _capture,
                  builder: (context, _) => AnimatedOpacity(
                    duration: FaroMotion.fast,
                    opacity: _capture.isOpen ? 0 : 1,
                    child: IgnorePointer(ignoring: _capture.isOpen, child: CaptureFab(controller: _capture, size: _fabSize)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  const _DockItem({required this.index, required this.shell, required this.icon, required this.label});

  final int index;
  final StatefulNavigationShell shell;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final selected = shell.currentIndex == index;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (!selected) Haptics.selection(context);
          shell.goBranch(index, initialLocation: selected);
        },
        child: SizedBox(
          height: double.infinity,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedScale(
                duration: FaroMotion.normal,
                curve: Curves.easeOutBack,
                scale: selected ? 1.08 : 1,
                child: Icon(icon, size: 22, color: selected ? palette.beaconGold : palette.textSecondary),
              ),
              const SizedBox(height: 4),
              AnimatedContainer(
                duration: FaroMotion.normal,
                width: selected ? 16 : 0,
                height: 3,
                decoration: BoxDecoration(color: palette.beaconGold, borderRadius: BorderRadius.circular(2)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
