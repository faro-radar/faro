import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../design_system/tokens.dart';
import '../design_system/typography.dart';
import 'motion_scope.dart';
import 'motion_tokens.dart';

/// Dual-Zone Action Window timeline: Safe Zone + highlighted Action Window,
/// a pulsing "Oggi" cursor and an elastic fill on entrance. Painted by a
/// [CustomPainter] inside a [RepaintBoundary]; animations never rebuild widgets.
class DualZoneProgressBar extends StatefulWidget {
  const DualZoneProgressBar({
    super.key,
    required this.progress,
    required this.actionZoneStart,
    required this.statusColor,
    this.height = 10,
    this.showTodayLabel = false,
  });

  /// Elapsed share of the cycle (0..1): where "today" sits.
  final double progress;

  /// Where the Action Window starts (0..1).
  final double actionZoneStart;
  final Color statusColor;
  final double height;
  final bool showTodayLabel;

  @override
  State<DualZoneProgressBar> createState() => _DualZoneProgressBarState();
}

class _DualZoneProgressBarState extends State<DualZoneProgressBar> with TickerProviderStateMixin {
  late final AnimationController _fill = AnimationController.unbounded(vsync: this);
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MotionScope.reduceMotion(context)) {
      _fill.value = widget.progress;
    } else {
      _fill.animateWith(FaroMotion.spring(FaroMotion.pop, 0, widget.progress.clamp(0, 1), 0));
      _pulse.repeat();
    }
  }

  @override
  void didUpdateWidget(DualZoneProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.progress != widget.progress) {
      if (MotionScope.reduceMotion(context)) {
        _fill.value = widget.progress;
      } else {
        _fill.animateWith(
          FaroMotion.spring(FaroMotion.fluid, _fill.value, widget.progress.clamp(0, 1), _fill.velocity),
        );
      }
    }
  }

  @override
  void dispose() {
    _fill.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final percent = (widget.progress * 100).round();
    final windowPercent = (widget.actionZoneStart * 100).round();
    return Semantics(
      label: 'Avanzamento ciclo $percent%, finestra d\'azione dal $windowPercent%',
      value: '$percent%',
      child: RepaintBoundary(
        child: SizedBox(
          width: double.infinity,
          height: widget.height + (widget.showTodayLabel ? 18 : 8),
          child: CustomPaint(
            painter: DualZonePainter(
              fill: _fill,
              pulse: _pulse,
              actionZoneStart: widget.actionZoneStart.clamp(0, 1),
              statusColor: widget.statusColor,
              track: palette.bgElevated2,
              hairline: palette.borderHairline,
              safeFill: palette.textSecondary.withValues(alpha: palette.isDark ? 0.55 : 0.45),
              cursor: palette.textPrimary,
              barHeight: widget.height,
              todayLabel: widget.showTodayLabel ? 'Oggi' : null,
              labelColor: palette.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class DualZonePainter extends CustomPainter {
  DualZonePainter({
    required this.fill,
    required this.pulse,
    required this.actionZoneStart,
    required this.statusColor,
    required this.track,
    required this.hairline,
    required this.safeFill,
    required this.cursor,
    required this.barHeight,
    required this.todayLabel,
    required this.labelColor,
  }) : super(repaint: Listenable.merge([fill, pulse]));

  final Animation<double> fill;
  final Animation<double> pulse;
  final double actionZoneStart;
  final Color statusColor;
  final Color track;
  final Color hairline;
  final Color safeFill;
  final Color cursor;
  final double barHeight;
  final String? todayLabel;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < barHeight * 2) return;
    final top = todayLabel == null ? (size.height - barHeight) / 2 : size.height - barHeight - 2;
    final bar = Rect.fromLTWH(0, top, size.width, barHeight);
    final radius = Radius.circular(barHeight / 2);
    final rrect = RRect.fromRectAndRadius(bar, radius);

    // Track + Action Window zone (status-tinted).
    canvas.drawRRect(rrect, Paint()..color = track);
    final zoneLeft = bar.left + bar.width * actionZoneStart;
    canvas.save();
    canvas.clipRRect(rrect);
    canvas.drawRect(
      Rect.fromLTRB(zoneLeft, bar.top, bar.right, bar.bottom),
      Paint()..color = statusColor.withValues(alpha: 0.16),
    );
    // Hatching inside the action zone: editorial, instrument-like.
    final hatch = Paint()
      ..color = statusColor.withValues(alpha: 0.22)
      ..strokeWidth = 1;
    for (var x = zoneLeft; x < bar.right + barHeight; x += 5) {
      canvas.drawLine(Offset(x, bar.bottom), Offset(x + barHeight, bar.top), hatch);
    }

    // Elastic fill: neutral in the safe zone, status color once inside the window.
    final progress = fill.value.clamp(-0.05, 1.08);
    final fillRight = bar.left + bar.width * progress.clamp(0.0, 1.0);
    final safeRight = math.min(fillRight, zoneLeft);
    canvas.drawRect(Rect.fromLTRB(bar.left, bar.top, safeRight, bar.bottom), Paint()..color = safeFill);
    if (fillRight > zoneLeft) {
      canvas.drawRect(
        Rect.fromLTRB(zoneLeft, bar.top, fillRight, bar.bottom),
        Paint()..color = statusColor,
      );
    }
    canvas.restore();
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = hairline,
    );

    // Window boundary tick.
    canvas.drawLine(
      Offset(zoneLeft, bar.top - 3),
      Offset(zoneLeft, bar.bottom + 3),
      Paint()
        ..color = statusColor.withValues(alpha: 0.9)
        ..strokeWidth = 1.5,
    );

    // Pulsing "Oggi" cursor.
    final cx = fillRight.clamp(bar.left + barHeight / 2, bar.right - barHeight / 2);
    final cy = bar.center.dy;
    final wave = pulse.value;
    canvas.drawCircle(
      Offset(cx, cy),
      barHeight * (0.7 + wave * 0.9),
      Paint()..color = statusColor.withValues(alpha: 0.28 * (1 - wave)),
    );
    canvas.drawCircle(Offset(cx, cy), barHeight * 0.62, Paint()..color = cursor);
    canvas.drawCircle(Offset(cx, cy), barHeight * 0.32, Paint()..color = statusColor);

    if (todayLabel != null) {
      final tp = TextPainter(
        text: TextSpan(
          text: todayLabel,
          style: TextStyle(fontFamily: FaroType.sans, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: labelColor),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final x = (cx - tp.width / 2).clamp(0.0, size.width - tp.width);
      tp.paint(canvas, Offset(x, 0));
      tp.dispose();
    }
  }

  @override
  bool shouldRepaint(DualZonePainter oldDelegate) =>
      oldDelegate.actionZoneStart != actionZoneStart ||
      oldDelegate.statusColor != statusColor ||
      oldDelegate.track != track ||
      oldDelegate.barHeight != barHeight ||
      oldDelegate.todayLabel != todayLabel;
}
