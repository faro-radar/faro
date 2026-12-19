import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../motion/motion_scope.dart';
import '../motion/motion_tokens.dart';
import '../motion/tactile_pressable.dart';
import '../rust_bridge/api/types.dart';
import 'aero.dart';
import 'theme.dart';
import 'tokens.dart';
import 'typography.dart';

/// Lucide icon vocabulary (vector icons only, never emoji).
abstract final class FaroIcons {
  static IconData category(CategoryDto c) => switch (c) {
        CategoryDto.identityDocument => LucideIcons.idCard,
        CategoryDto.warrantyReturn => LucideIcons.shieldCheck,
        CategoryDto.subscriptionTrial => LucideIcons.repeat,
        CategoryDto.contractPromo => LucideIcons.fileSignature,
        CategoryDto.vehicleAsset => LucideIcons.car,
        CategoryDto.homeMaintenance => LucideIcons.house,
        CategoryDto.healthRecurring => LucideIcons.heartPulse,
        CategoryDto.custom => LucideIcons.sparkles,
      };

  /// Icon names coming from Rust (spaces, blueprints).
  static IconData named(String name) => switch (name) {
        'user' => LucideIcons.user,
        'users' => LucideIcons.users,
        'house' => LucideIcons.house,
        'car' => LucideIcons.car,
        'cpu' => LucideIcons.cpu,
        'repeat' => LucideIcons.repeat,
        'plane' => LucideIcons.plane,
        'id-card' => LucideIcons.idCard,
        'car-front' => LucideIcons.carFront,
        'heart-pulse' => LucideIcons.heartPulse,
        'stamp' => LucideIcons.stamp,
        'smartphone' => LucideIcons.smartphone,
        'washing-machine' => LucideIcons.washingMachine,
        'package-open' => LucideIcons.packageOpen,
        'wifi' => LucideIcons.wifi,
        'zap' => LucideIcons.zap,
        'key-round' => LucideIcons.keyRound,
        'smartphone-nfc' => LucideIcons.smartphoneNfc,
        'credit-card' => LucideIcons.creditCard,
        'timer' => LucideIcons.timer,
        'tv' => LucideIcons.tv,
        'app-window' => LucideIcons.appWindow,
        'dumbbell' => LucideIcons.dumbbell,
        'globe' => LucideIcons.globe,
        'shield' => LucideIcons.shield,
        'clipboard-check' => LucideIcons.clipboardCheck,
        'receipt' => LucideIcons.receipt,
        'wrench' => LucideIcons.wrench,
        'flame' => LucideIcons.flame,
        'air-vent' => LucideIcons.airVent,
        'house-plus' => LucideIcons.housePlus,
        'smile' => LucideIcons.smile,
        'stethoscope' => LucideIcons.stethoscope,
        'pill' => LucideIcons.pill,
        'shield-check' => LucideIcons.shieldCheck,
        'file-signature' => LucideIcons.fileSignature,
        'sparkles' => LucideIcons.sparkles,
        _ => LucideIcons.circleDot,
      };
}

/// Aero glass: frosted, with a white sheen on the upper half and a bright
/// rim, over an isolated BackdropFilter.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.borderRadius = FaroRadius.card,
    this.padding = EdgeInsets.zero,
    this.blur = 22,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsets padding;
  final double blur;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final radius = BorderRadius.circular(borderRadius);
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: radius, boxShadow: AeroGel.shadow(palette, lift: 0.8)),
        child: ClipRRect(
          borderRadius: radius,
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: palette.bgGlass,
                borderRadius: radius,
                border: Border.all(color: palette.borderHairline),
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: AeroGel.sheen(palette)))),
                  ),
                  Positioned(
                    top: 0,
                    left: borderRadius / 2,
                    right: borderRadius / 2,
                    child: Container(height: 1, color: palette.borderTopSpecular),
                  ),
                  Padding(padding: padding, child: child),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fades the scrolling content out behind a floating bar, so no half line of
/// text shows below it. Purely visual: ignores touches and semantics.
class BottomFade extends StatelessWidget {
  const BottomFade({super.key, required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    final background = FaroPalette.of(context).skyBottom;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, 0.55, 1],
                colors: [background.withValues(alpha: 0), background.withValues(alpha: 0.82), background],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Elevated editorial surface (cards, sections).
class FaroSurface extends StatelessWidget {
  const FaroSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(FaroRadius.cardPadding),
    this.borderRadius = FaroRadius.card,
    this.color,
  });

  final Widget child;
  final EdgeInsets padding;
  final double borderRadius;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? palette.bgElevated1,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: palette.borderHairline),
      ),
      child: child,
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.status, required this.label});

  final HorizonStatusDto status;
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final color = palette.statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(FaroRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: palette.ink(color), letterSpacing: 0.2)),
        ],
      ),
    );
  }
}

/// iOS-style inset group: one glass card holding rows separated by hairlines
/// that start after the leading icon, as in Settings or Reminders.
class InsetGroup extends StatelessWidget {
  const InsetGroup({super.key, required this.children, this.dividerIndent = 60});

  final List<Widget> children;
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return GlassPanel(
      borderRadius: 22,
      child: AnimatedSize(
        duration: MotionScope.reduceMotion(context) ? Duration.zero : FaroMotion.normal,
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) Padding(padding: EdgeInsets.only(left: dividerIndent), child: Container(height: 0.8, color: palette.borderHairline)),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// Entrance on a spring: fades in and rises 12 px, [index] × 40 ms after the
/// first frame. Instant with reduced motion.
class SpringEntrance extends StatefulWidget {
  const SpringEntrance({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  State<SpringEntrance> createState() => _SpringEntranceState();
}

class _SpringEntranceState extends State<SpringEntrance> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController.unbounded(vsync: this);
  Timer? _delay;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_delay != null || _controller.value != 0) return;
    if (MotionScope.reduceMotion(context)) {
      _controller.value = 1;
      return;
    }
    _delay = Timer(Duration(milliseconds: 40 * widget.index.clamp(0, 8)), () {
      if (mounted) _controller.animateWith(SpringSimulation(FaroMotion.fluid, 0, 1, 0));
    });
  }

  @override
  void dispose() {
    _delay?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final t = _controller.value;
          return Opacity(
            opacity: t.clamp(0.0, 1.0),
            child: Transform.translate(offset: Offset(0, 12 * (1 - t)), child: child),
          );
        },
        child: widget.child,
      );
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.label, this.trailing});

  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(FaroSpace.x1, FaroSpace.x6, FaroSpace.x1, FaroSpace.x3),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(label.toUpperCase(), style: FaroType.overline(palette.textSecondary)),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

enum FaroButtonKind { primary, secondary, quiet, success, danger }

class FaroButton extends StatelessWidget {
  const FaroButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.kind = FaroButtonKind.primary,
    this.expand = false,
    this.dense = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final FaroButtonKind kind;
  final bool expand;

  /// For narrow columns: smaller type on up to two lines, never an ellipsis.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final (bg, fg, border) = switch (kind) {
      FaroButtonKind.primary => (palette.beacon, palette.onBeacon, null),
      FaroButtonKind.success => (palette.statusCalm, palette.onCalm, null),
      FaroButtonKind.danger => (palette.statusUrgent.withValues(alpha: 0.12), palette.ink(palette.statusUrgent), palette.statusUrgent.withValues(alpha: 0.4)),
      FaroButtonKind.secondary => (palette.bgElevated2, palette.textPrimary, palette.borderHairline),
      FaroButtonKind.quiet => (Colors.transparent, palette.textSecondary, null),
    };
    final gel = kind == FaroButtonKind.primary || kind == FaroButtonKind.success;
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[Icon(icon, size: dense ? 16 : 18, color: fg), const SizedBox(width: FaroSpace.x2)],
        Flexible(
          // One line that shrinks a little on narrow phones, never an ellipsis.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: dense ? 2 : 1,
              textAlign: TextAlign.center,
              style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: dense ? 13 : 15, height: dense ? 1.15 : null, letterSpacing: -0.1),
            ),
          ),
        ),
      ],
    );
    return Opacity(
      opacity: onPressed == null ? 0.45 : 1,
      child: TactilePressable(
        onTap: onPressed,
        semanticLabel: label,
        child: Container(
          height: 52,
          padding: EdgeInsets.symmetric(horizontal: dense ? FaroSpace.x3 : FaroSpace.x5),
          decoration: BoxDecoration(
            // Solid kinds are Aero "gel": glossy upper half, bright rim, soft lift.
            color: gel ? null : bg,
            gradient: gel ? AeroGel.fill(palette, bg) : null,
            borderRadius: BorderRadius.circular(FaroRadius.pill),
            border: Border.all(color: border ?? (gel ? Colors.white.withValues(alpha: palette.isDark ? 0.35 : 0.6) : Colors.transparent)),
            boxShadow: gel ? [BoxShadow(color: bg.withValues(alpha: 0.32), blurRadius: 14, offset: const Offset(0, 5))] : null,
          ),
          child: content,
        ),
      ),
    );
  }
}

/// Copyable field of the Action Kit (customer code, serial, policy, amount):
/// one tap copies it and shows a morphing micro-toast.
class CopyField extends StatefulWidget {
  const CopyField({super.key, required this.label, required this.value, this.mono = true});

  final String label;
  final String value;
  final bool mono;

  @override
  State<CopyField> createState() => _CopyFieldState();
}

class _CopyFieldState extends State<CopyField> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.value));
    if (!mounted) return;
    Haptics.selection(context);
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return TactilePressable(
      onTap: _copy,
      semanticLabel: 'Copia ${widget.label}: ${widget.value}',
      child: Container(
        padding: const EdgeInsets.all(FaroSpace.x3),
        decoration: BoxDecoration(
          color: palette.bgElevated2,
          borderRadius: BorderRadius.circular(FaroRadius.control),
          border: Border.all(color: _copied ? palette.statusCalm.withValues(alpha: 0.6) : palette.borderHairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(child: Text(widget.label, style: FaroType.overline(palette.textSecondary))),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
                  child: _copied
                      ? Text('Copiato', key: const ValueKey('ok'), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: palette.ink(palette.statusCalm)))
                      : Icon(LucideIcons.copy, key: const ValueKey('copy'), size: 14, color: palette.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              widget.value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: widget.mono
                  ? FaroType.number(size: 14, color: palette.textPrimary)
                  : TextStyle(fontWeight: FontWeight.w600, color: palette.textPrimary),
            ),
          ],
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.action});

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: FaroSpace.x10, horizontal: FaroSpace.x6),
      child: Column(
        children: [
          Icon(icon, size: 36, color: palette.beacon),
          const SizedBox(height: FaroSpace.x4),
          Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: FaroSpace.x2),
          Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
          if (action != null) ...[const SizedBox(height: FaroSpace.x5), action!],
        ],
      ),
    );
  }
}

/// Shows a floating SnackBar with an optional undo action.
void showFaroSnack(BuildContext context, String message, {String? actionLabel, VoidCallback? onAction}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 4),
        action: actionLabel == null || onAction == null ? null : SnackBarAction(label: actionLabel, onPressed: onAction),
      ),
    );
}
