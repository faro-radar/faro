import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../design_system/tokens.dart';
import '../design_system/typography.dart';
import 'motion_scope.dart';
import 'motion_tokens.dart';

/// "Mesi Pesanti": 12 bars growing in a 28 ms stagger. Dragging moves a
/// magnetic crosshair between months with a selection click on every change,
/// dimming inactive bars to alpha 0.38.
class InteractiveHeavyMonthsChart extends StatefulWidget {
  const InteractiveHeavyMonthsChart({
    super.key,
    required this.totals,
    required this.labels,
    required this.heavy,
    required this.threshold,
    required this.selected,
    required this.onSelected,
    this.height = 196,
  });

  /// Month totals in currency units (Float32List from Rust works as-is).
  final List<double> totals;
  final List<String> labels;
  final List<bool> heavy;
  final double threshold;
  final int selected;
  final ValueChanged<int> onSelected;
  final double height;

  @override
  State<InteractiveHeavyMonthsChart> createState() => _InteractiveHeavyMonthsChartState();
}

class _InteractiveHeavyMonthsChartState extends State<InteractiveHeavyMonthsChart> with SingleTickerProviderStateMixin {
  late final AnimationController _grow = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 620 + FaroMotion.barStagger.inMilliseconds * 11),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MotionScope.reduceMotion(context)) {
      _grow.value = 1;
    } else {
      _grow.forward();
    }
  }

  @override
  void dispose() {
    _grow.dispose();
    super.dispose();
  }

  int _indexAt(double dx, double width) {
    final count = widget.totals.length;
    if (count == 0) return 0;
    return (dx / width * count).floor().clamp(0, count - 1);
  }

  void _select(int index) {
    if (index == widget.selected) return;
    Haptics.selection(context);
    widget.onSelected(index);
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return Semantics(
      label: 'Grafico dei prossimi 12 mesi. Mese selezionato: ${widget.labels.isEmpty ? '' : widget.labels[widget.selected]}',
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _select(_indexAt(d.localPosition.dx, width)),
              onHorizontalDragUpdate: (d) => _select(_indexAt(d.localPosition.dx, width)),
              child: CustomPaint(
                size: Size(width, widget.height),
                painter: HeavyMonthsPainter(
                  grow: _grow,
                  totals: widget.totals,
                  labels: widget.labels,
                  heavy: widget.heavy,
                  threshold: widget.threshold,
                  selected: widget.selected,
                  palette: palette,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class HeavyMonthsPainter extends CustomPainter {
  HeavyMonthsPainter({
    required this.grow,
    required this.totals,
    required this.labels,
    required this.heavy,
    required this.threshold,
    required this.selected,
    required this.palette,
  }) : super(repaint: grow);

  final Animation<double> grow;
  final List<double> totals;
  final List<String> labels;
  final List<bool> heavy;
  final double threshold;
  final int selected;
  final FaroPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final count = totals.length;
    if (count == 0) return;
    const labelSpace = 22.0;
    final chartHeight = size.height - labelSpace;
    final maxValue = math.max(totals.fold<double>(0, math.max), threshold) * 1.12;
    final slot = size.width / count;
    final barWidth = slot * 0.56;
    final elapsedMs = grow.value * (620 + FaroMotion.barStagger.inMilliseconds * 11);

    // Peak threshold guide.
    if (maxValue > 0) {
      final y = chartHeight * (1 - threshold / maxValue);
      final dash = Paint()
        ..color = palette.statusApproaching.withValues(alpha: 0.55)
        ..strokeWidth = 1;
      for (var x = 0.0; x < size.width; x += 8) {
        canvas.drawLine(Offset(x, y), Offset(x + 4, y), dash);
      }
    }

    for (var i = 0; i < count; i++) {
      final local = ((elapsedMs - i * FaroMotion.barStagger.inMilliseconds) / 620).clamp(0.0, 1.0);
      final eased = Curves.easeOutBack.transform(local);
      final value = maxValue == 0 ? 0.0 : totals[i] / maxValue;
      final barHeight = math.max(chartHeight * value * eased, totals[i] > 0 ? 3.0 : 1.0);
      final left = slot * i + (slot - barWidth) / 2;
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(left, chartHeight - barHeight, barWidth, barHeight),
        topLeft: const Radius.circular(6),
        topRight: const Radius.circular(6),
      );
      final isSelected = i == selected;
      final base = heavy.length > i && heavy[i] ? palette.statusActionWindow : palette.beaconGold;
      final alpha = isSelected ? 1.0 : 0.38;
      canvas.drawRRect(rect, Paint()..color = base.withValues(alpha: alpha));

      final tp = TextPainter(
        text: TextSpan(
          text: labels.length > i ? labels[i].split(' ').first : '',
          style: TextStyle(
            fontFamily: FaroType.sans,
            fontSize: 10,
            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
            color: isSelected ? palette.textPrimary : palette.textSecondary,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(slot * i + (slot - tp.width) / 2, chartHeight + 6));
      tp.dispose();
    }

    // Magnetic crosshair.
    final cx = slot * selected + slot / 2;
    canvas.drawLine(
      Offset(cx, 0),
      Offset(cx, chartHeight),
      Paint()
        ..color = palette.textPrimary.withValues(alpha: 0.35)
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(HeavyMonthsPainter oldDelegate) =>
      oldDelegate.selected != selected ||
      oldDelegate.totals != totals ||
      oldDelegate.palette != palette ||
      oldDelegate.threshold != threshold;
}

/// One slice of the category donut.
@immutable
class DonutSlice {
  const DonutSlice({required this.label, required this.value, required this.color});

  final String label;
  final double value;
  final Color color;
}

/// Interactive donut: arcs sweep in, the tapped slice expands radially +6 px.
class InteractiveCategoryDonut extends StatefulWidget {
  const InteractiveCategoryDonut({
    super.key,
    required this.slices,
    required this.selected,
    required this.onSelected,
    this.size = 168,
    this.center,
  });

  final List<DonutSlice> slices;
  final int? selected;
  final ValueChanged<int?> onSelected;
  final double size;
  final Widget? center;

  @override
  State<InteractiveCategoryDonut> createState() => _InteractiveCategoryDonutState();
}

class _InteractiveCategoryDonutState extends State<InteractiveCategoryDonut> with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MotionScope.reduceMotion(context)) {
      _sweep.value = 1;
    } else {
      _sweep.forward();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  int? _hit(Offset local) {
    final center = Offset(widget.size / 2, widget.size / 2);
    final v = local - center;
    final r = v.distance;
    if (r < widget.size * 0.28 || r > widget.size / 2 + 8) return null;
    var angle = math.atan2(v.dy, v.dx) + math.pi / 2;
    if (angle < 0) angle += 2 * math.pi;
    final total = widget.slices.fold<double>(0, (s, e) => s + e.value);
    if (total <= 0) return null;
    var acc = 0.0;
    for (var i = 0; i < widget.slices.length; i++) {
      acc += widget.slices[i].value / total * 2 * math.pi;
      if (angle <= acc) return i;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return Semantics(
      label: 'Ripartizione per categoria',
      child: GestureDetector(
        onTapUp: (d) {
          final hit = _hit(d.localPosition);
          Haptics.selection(context);
          widget.onSelected(hit == widget.selected ? null : hit);
        },
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: Size.square(widget.size),
                painter: _DonutPainter(
                  sweep: _sweep,
                  slices: widget.slices,
                  selected: widget.selected,
                  track: palette.bgElevated2,
                ),
              ),
              if (widget.center != null) widget.center!,
            ],
          ),
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({required this.sweep, required this.slices, required this.selected, required this.track})
      : super(repaint: sweep);

  final Animation<double> sweep;
  final List<DonutSlice> slices;
  final int? selected;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final baseRadius = size.width / 2 - 10;
    final stroke = size.width * 0.107;
    canvas.drawCircle(center, baseRadius, Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke);
    final total = slices.fold<double>(0, (s, e) => s + e.value);
    if (total <= 0) return;
    final progress = Curves.easeOutCubic.transform(sweep.value);
    var start = -math.pi / 2;
    for (var i = 0; i < slices.length; i++) {
      final full = slices[i].value / total * 2 * math.pi;
      final angle = full * progress;
      final isSelected = selected == i;
      final radius = baseRadius + (isSelected ? 6 : 0);
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start + 0.015,
        math.max(angle - 0.03, 0.001),
        false,
        Paint()
          ..color = slices[i].color.withValues(alpha: selected == null || isSelected ? 1 : 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = isSelected ? stroke + 4 : stroke
          ..strokeCap = StrokeCap.butt,
      );
      start += full;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter oldDelegate) =>
      oldDelegate.selected != selected || oldDelegate.slices != slices || oldDelegate.track != track;
}
