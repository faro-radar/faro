import 'dart:ui' show PathMetric;

import 'package:flutter/semantics.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../design_system/tokens.dart';
import 'motion_scope.dart';
import 'motion_tokens.dart';

/// Elastic Swipe-to-Act.
///
/// * Right: 1:1 translation up to 96 px, then rubber-banding. Crossing the
///   threshold fires a single medium haptic, the emerald background expands
///   and a vector checkmark draws itself (`PathMetric.extractPath`). Releasing
///   below the threshold springs back conserving the fling velocity.
/// * Left: three magnetic snooze notches (+1g / +3g / +7g at -72 / -132 /
///   -192 px) that scale to 1.12 with a selection click on every crossing.
class SwipeableRadarCard extends StatefulWidget {
  const SwipeableRadarCard({
    super.key,
    required this.child,
    required this.onCommitRight,
    required this.onSnooze,
    this.rightLabel = 'Risolvi',
    this.borderRadius = FaroRadius.card,
  });

  final Widget child;
  final VoidCallback onCommitRight;
  final ValueChanged<int> onSnooze;
  final String rightLabel;
  final double borderRadius;

  @override
  State<SwipeableRadarCard> createState() => SwipeableRadarCardState();
}

@visibleForTesting
class SwipeableRadarCardState extends State<SwipeableRadarCard> with SingleTickerProviderStateMixin {
  late final AnimationController _offset = AnimationController.unbounded(vsync: this);
  double _raw = 0;
  bool _armedRight = false;
  int _notch = -1;

  /// Index of the deepest snooze notch reached (-1 = none). Visible for tests.
  int get notch => _notch;
  bool get armedRight => _armedRight;
  double get offset => _offset.value;

  static double resist(double raw) {
    const commit = FaroMotion.swipeCommitPx;
    final deepest = FaroMotion.snoozeStepsPx.last;
    if (raw > commit) return commit + (raw - commit) * 0.35;
    if (raw < deepest) return deepest + (raw - deepest) * 0.35;
    return raw;
  }

  void _onUpdate(DragUpdateDetails d) {
    _raw += d.primaryDelta ?? 0;
    final value = resist(_raw);
    _offset.value = value;
    final armed = value >= FaroMotion.swipeCommitPx;
    if (armed && !_armedRight) Haptics.medium(context);
    var notch = -1;
    for (var i = 0; i < FaroMotion.snoozeStepsPx.length; i++) {
      if (value <= FaroMotion.snoozeStepsPx[i]) notch = i;
    }
    if (notch != _notch) Haptics.selection(context);
    if (armed != _armedRight || notch != _notch) {
      setState(() {
        _armedRight = armed;
        _notch = notch;
      });
    }
  }

  void _onEnd(DragEndDetails d) {
    final raw = d.primaryVelocity ?? 0;
    final velocity = raw.isFinite ? raw.clamp(-6000.0, 6000.0) : 0.0;
    if (_armedRight) {
      widget.onCommitRight();
    } else if (_notch >= 0) {
      widget.onSnooze(FaroMotion.snoozeDays[_notch]);
    }
    _raw = 0;
    setState(() {
      _armedRight = false;
      _notch = -1;
    });
    if (MotionScope.reduceMotion(context)) {
      _offset.value = 0;
    } else {
      _offset.animateWith(FaroMotion.spring(FaroMotion.snappy, _offset.value, 0, velocity));
    }
  }

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return Semantics(
      customSemanticsActions: {
        CustomSemanticsAction(label: widget.rightLabel): widget.onCommitRight,
        const CustomSemanticsAction(label: 'Posticipa di 1 giorno'): () => widget.onSnooze(1),
        const CustomSemanticsAction(label: 'Posticipa di 3 giorni'): () => widget.onSnooze(3),
        const CustomSemanticsAction(label: 'Posticipa di 7 giorni'): () => widget.onSnooze(7),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragUpdate: _onUpdate,
        onHorizontalDragEnd: _onEnd,
        onHorizontalDragCancel: () => _onEnd(DragEndDetails()),
        child: AnimatedBuilder(
          animation: _offset,
          builder: (context, child) {
            final dx = _offset.value;
            // At rest nothing is behind the row (it may sit on glass); while it
            // moves it fades to a solid surface over the coloured reveal.
            final lift = (dx.abs() / 20).clamp(0.0, 1.0);
            return Stack(
              children: [
                if (lift > 0)
                  Positioned.fill(
                    child: ClipRRect(
                    borderRadius: BorderRadius.circular(widget.borderRadius),
                    child: dx >= 0
                        ? _RightReveal(
                            progress: (dx / FaroMotion.swipeCommitPx).clamp(0.0, 1.0),
                            armed: _armedRight,
                            color: palette.statusCalm,
                            textColor: palette.textPrimary,
                            label: widget.rightLabel,
                          )
                        : _LeftReveal(offset: -dx, notch: _notch, palette: palette),
                  ),
                ),
                Transform.translate(
                  offset: Offset(dx, 0),
                  child: lift == 0
                      ? child
                      : DecoratedBox(
                          decoration: BoxDecoration(
                            color: palette.bgElevated1.withValues(alpha: lift),
                            borderRadius: BorderRadius.circular(widget.borderRadius),
                          ),
                          child: child,
                        ),
                ),
              ],
            );
          },
          child: widget.child,
        ),
      ),
    );
  }
}

class _RightReveal extends StatelessWidget {
  const _RightReveal({required this.progress, required this.armed, required this.color, required this.textColor, required this.label});

  final double progress;
  final bool armed;
  final Color color;
  final Color textColor;
  final String label;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final palette = FaroPalette.of(context);
        final width = constraints.maxWidth;
        final expanded = armed ? width : FaroMotion.swipeCommitPx * progress + 24;
        return Stack(
          children: [
            AnimatedContainer(
              duration: FaroMotion.normal,
              curve: Curves.easeOutCubic,
              width: expanded,
              decoration: BoxDecoration(color: color.withValues(alpha: armed ? 0.9 : 0.25 + 0.35 * progress)),
            ),
            Positioned(
              left: FaroSpace.x5,
              top: 0,
              bottom: 0,
              child: Row(
                children: [
                  CustomPaint(
                    size: const Size(22, 22),
                    painter: CheckmarkPainter(progress: progress, color: armed ? palette.onCalm : textColor),
                  ),
                  const SizedBox(width: FaroSpace.x2),
                  Opacity(
                    opacity: progress,
                    child: Text(label, style: TextStyle(color: armed ? palette.onCalm : textColor, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Vector checkmark drawn progressively with [PathMetric.extractPath].
class CheckmarkPainter extends CustomPainter {
  CheckmarkPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.18, size.height * 0.54)
      ..lineTo(size.width * 0.42, size.height * 0.76)
      ..lineTo(size.width * 0.84, size.height * 0.26);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final metrics = path.computeMetrics().toList();
    final total = metrics.fold<double>(0, (sum, m) => sum + m.length);
    var remaining = total * progress.clamp(0.0, 1.0);
    for (final PathMetric metric in metrics) {
      if (remaining <= 0) break;
      final length = remaining.clamp(0.0, metric.length);
      canvas.drawPath(metric.extractPath(0, length), paint);
      remaining -= length;
    }
  }

  @override
  bool shouldRepaint(CheckmarkPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

class _LeftReveal extends StatelessWidget {
  const _LeftReveal({required this.offset, required this.notch, required this.palette});

  final double offset;
  final int notch;
  final FaroPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: palette.bgElevated2,
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.only(right: FaroSpace.x3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = FaroMotion.snoozeDays.length - 1; i >= 0; i--)
            _Notch(
              label: '+${FaroMotion.snoozeDays[i]}g',
              active: notch >= i,
              visible: offset > (-FaroMotion.snoozeStepsPx[i]) - 56,
              palette: palette,
            ),
          Padding(
            padding: const EdgeInsets.only(left: FaroSpace.x1),
            child: Icon(LucideIcons.alarmClock, size: 18, color: palette.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _Notch extends StatelessWidget {
  const _Notch({required this.label, required this.active, required this.visible, required this.palette});

  final String label;
  final bool active;
  final bool visible;
  final FaroPalette palette;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      duration: FaroMotion.fast,
      opacity: visible ? 1 : 0,
      child: AnimatedScale(
        duration: FaroMotion.fast,
        curve: Curves.easeOutBack,
        scale: active ? 1.12 : 1,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: active ? palette.beacon : palette.bgElevated1,
            borderRadius: BorderRadius.circular(FaroRadius.pill),
            border: Border.all(color: palette.borderHairline),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'JetBrainsMono',
              fontWeight: FontWeight.w700,
              fontSize: 12,
              color: active ? palette.onBeacon : palette.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
