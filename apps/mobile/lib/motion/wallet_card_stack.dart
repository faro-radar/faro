import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../design_system/tokens.dart';
import 'motion_scope.dart';
import 'motion_tokens.dart';
import 'tactile_pressable.dart';

/// Apple Wallet-style deck: stacked cards with perspective depth
/// (scale 0.94 → 0.97 → 1.0, progressive translateY), elastic pull-down
/// widening driven by [pullDown] (overscroll), and a fan-out/fold toggle on
/// the header with a FaroMotion.fluid spring and a rotating chevron.
class WalletCardStack extends StatefulWidget {
  const WalletCardStack({
    super.key,
    required this.title,
    required this.accent,
    required this.icon,
    required this.cards,
    this.cardHeight = 104,
    this.pullDown,
    this.initiallyExpanded = false,
  });

  final String title;
  final Color accent;
  final IconData icon;
  final List<Widget> cards;
  final double cardHeight;
  final ValueListenable<double>? pullDown;
  final bool initiallyExpanded;

  @override
  State<WalletCardStack> createState() => WalletCardStackState();
}

@visibleForTesting
class WalletCardStackState extends State<WalletCardStack> with SingleTickerProviderStateMixin {
  late final AnimationController _fan = AnimationController.unbounded(vsync: this, value: widget.initiallyExpanded ? 1 : 0);
  late bool _expanded = widget.initiallyExpanded;

  bool get expanded => _expanded;

  static const double _peek = 18;
  static const double _gap = 12;

  void toggle() {
    Haptics.selection(context);
    setState(() => _expanded = !_expanded);
    final target = _expanded ? 1.0 : 0.0;
    if (MotionScope.reduceMotion(context)) {
      _fan.value = target;
    } else {
      _fan.animateWith(SpringSimulation(FaroMotion.fluid, _fan.value, target, _fan.velocity));
    }
  }

  @override
  void dispose() {
    _fan.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final count = widget.cards.length;
    final pull = widget.pullDown ?? const AlwaysStoppedAnimation<double>(0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TactilePressable(
          onTap: toggle,
          semanticLabel: '${widget.title}, $count schede, ${_expanded ? 'aperto' : 'chiuso'}',
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: FaroSpace.x2),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: widget.accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(widget.icon, size: 16, color: widget.accent),
                ),
                const SizedBox(width: FaroSpace.x3),
                Expanded(
                  child: Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
                ),
                Text('$count', style: TextStyle(fontFamily: 'JetBrainsMono', color: palette.textSecondary, fontWeight: FontWeight.w600)),
                const SizedBox(width: FaroSpace.x2),
                AnimatedBuilder(
                  animation: _fan,
                  builder: (context, child) => Transform.rotate(
                    angle: _fan.value.clamp(0.0, 1.0) * math.pi,
                    child: child,
                  ),
                  child: Icon(LucideIcons.chevronDown, size: 18, color: palette.textSecondary),
                ),
              ],
            ),
          ),
        ),
        AnimatedBuilder(
          animation: Listenable.merge([_fan, pull]),
          builder: (context, _) {
            final f = _fan.value;
            final widen = pull.value.clamp(0.0, 1.0);
            final collapsedStep = _peek + widen * 22;
            final expandedStep = widget.cardHeight + _gap;
            final step = _lerp(collapsedStep, expandedStep, f);
            final visibleCollapsed = math.min(count, 3);
            final collapsedHeight = widget.cardHeight + (visibleCollapsed - 1) * collapsedStep;
            final expandedHeight = count * expandedStep - _gap;
            final height = count == 0 ? 0.0 : _lerp(collapsedHeight, expandedHeight, f.clamp(0.0, 1.2));
            return SizedBox(
              height: math.max(height, 0),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (var i = count - 1; i >= 0; i--)
                    _positioned(i, count, step, f, widget.cards[i]),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _positioned(int i, int count, double step, double f, Widget card) {
    // Depth: the front card is index 0; deeper cards shrink and fade.
    final depth = math.min(i, 3).toDouble();
    final collapsedScale = const [1.0, 0.97, 0.94, 0.94][depth.toInt()];
    final scale = _lerp(collapsedScale, 1.0, f.clamp(0.0, 1.0));
    final hiddenInCollapsed = i >= 3;
    final opacity = hiddenInCollapsed ? f.clamp(0.0, 1.0) : 1.0;
    final y = i * step;
    return Positioned(
      left: 0,
      right: 0,
      top: y,
      height: widget.cardHeight,
      child: Opacity(
        opacity: opacity,
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.topCenter,
          child: IgnorePointer(ignoring: f < 0.5 && i > 0, child: card),
        ),
      ),
    );
  }
}

double _lerp(double a, double b, double t) => a + (b - a) * t;
