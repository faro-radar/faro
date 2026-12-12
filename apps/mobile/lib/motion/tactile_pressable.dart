import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../design_system/tokens.dart';
import 'motion_scope.dart';
import 'motion_tokens.dart';

/// Reactive press: scale 1.0 → 0.972 driven by a [SpringSimulation]
/// (FaroMotion.snappy), light haptic on touch-down, interruptible release.
class TactilePressable extends StatefulWidget {
  const TactilePressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.semanticLabel,
    this.pressedScale = FaroMotion.pressedScale,
    this.haptic = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? semanticLabel;
  final double pressedScale;
  final bool haptic;

  @override
  State<TactilePressable> createState() => _TactilePressableState();
}

class _TactilePressableState extends State<TactilePressable>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scale = AnimationController.unbounded(vsync: this, value: 1);

  void _springTo(double target) {
    if (MotionScope.reduceMotion(context)) {
      _scale.value = target;
      return;
    }
    _scale.animateWith(
      SpringSimulation(FaroMotion.snappy, _scale.value, target, _scale.velocity),
    );
  }

  @override
  void dispose() {
    _scale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    return Semantics(
      button: enabled,
      label: widget.semanticLabel,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: kFaroMinTouchTarget, minHeight: kFaroMinTouchTarget),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled
              ? (_) {
                  if (widget.haptic) Haptics.light(context);
                  _springTo(widget.pressedScale);
                }
              : null,
          onTapUp: enabled ? (_) => _springTo(1) : null,
          onTapCancel: enabled ? () => _springTo(1) : null,
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: AnimatedBuilder(
            animation: _scale,
            builder: (context, child) => Transform.scale(scale: _scale.value, child: child),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
