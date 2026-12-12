import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import 'motion_scope.dart';
import 'motion_tokens.dart';

/// Mechanical odometer: every digit scrolls vertically on a clipped 0–9
/// column, driven by a [SpringSimulation] (FaroMotion.odometer), staggered by
/// 40 ms per digit (right to left), with tabular figures. Non-digit glyphs
/// (€, separators, signs) stay still. One controller drives all columns.
class RollingNumber extends StatefulWidget {
  const RollingNumber({
    super.key,
    required this.text,
    required this.style,
    this.semanticsLabel,
  });

  /// Already formatted value, e.g. `€ 1.234,50` or `12`.
  final String text;
  final TextStyle style;
  final String? semanticsLabel;

  @override
  State<RollingNumber> createState() => _RollingNumberState();
}

class _RollingNumberState extends State<RollingNumber> with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  late List<double> _from;
  late List<double> _to;
  late String _glyphs;
  static final _spring = FaroMotion.spring(FaroMotion.odometer, 0, 1, 0);

  @override
  void initState() {
    super.initState();
    _glyphs = widget.text;
    _to = _digits(widget.text);
    _from = List<double>.of(_to);
    _clock.value = 1;
  }

  static List<double> _digits(String text) =>
      [for (final unit in text.codeUnits) (unit >= 48 && unit <= 57) ? (unit - 48).toDouble() : -1];

  /// Position of column [index] at the current clock time.
  double _position(int index) {
    final to = _to[index];
    if (to < 0) return -1;
    final from = _from[index] < 0 ? 0.0 : _from[index];
    final digitsAfter = _glyphs.length - 1 - index;
    final total = _clock.duration!.inMicroseconds / 1e6;
    final local = _clock.value * total - digitsAfter * FaroMotion.digitStagger.inMicroseconds / 1e6;
    if (local <= 0) return from;
    final progress = _spring.x(local);
    return from + (to - from) * progress;
  }

  @override
  void didUpdateWidget(RollingNumber oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text == widget.text) return;
    final next = _digits(widget.text);
    // Interruptible: start every column from where it is right now.
    final current = [for (var i = 0; i < _glyphs.length; i++) _position(i)];
    final from = List<double>.filled(next.length, 0);
    for (var i = 0; i < next.length; i++) {
      final fromRight = next.length - 1 - i;
      final oldIndex = current.length - 1 - fromRight;
      from[i] = oldIndex >= 0 && current[oldIndex] >= 0 ? current[oldIndex] : 0;
    }
    _from = from;
    _to = next;
    _glyphs = widget.text;
    if (MotionScope.reduceMotion(context)) {
      _clock.value = 1;
    } else {
      _clock.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Measure with the style the Text widgets will really use, inherited
    // line height included: otherwise columns and glyphs drift apart.
    final style = DefaultTextStyle.of(context).style.merge(widget.style).copyWith(fontFeatures: FaroMotionText.tabular);
    final painter = TextPainter(
      text: TextSpan(text: '0', style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final lineHeight = painter.height;
    final digitWidth = painter.width;
    painter.dispose();

    return Semantics(
      label: widget.semanticsLabel ?? widget.text,
      excludeSemantics: true,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _clock,
          builder: (context, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < _glyphs.length; i++)
                if (_glyphs[i] == ' ')
                  // A lone space ignores wordSpacing: apply it by hand.
                  SizedBox(width: digitWidth + (style.wordSpacing ?? 0))
                else if (_to[i] < 0)
                  Text(_glyphs[i], style: style)
                else
                  _DigitColumn(
                    position: _position(i),
                    lineHeight: lineHeight,
                    width: digitWidth,
                    style: style,
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DigitColumn extends StatelessWidget {
  const _DigitColumn({
    required this.position,
    required this.lineHeight,
    required this.width,
    required this.style,
  });

  final double position;
  final double lineHeight;
  final double width;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final clamped = position.clamp(-0.4, 9.4);
    return SizedBox(
      width: width,
      height: lineHeight,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: 0,
          maxHeight: double.infinity,
          child: Transform.translate(
            offset: Offset(0, -clamped * lineHeight),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var d = 0; d <= 9; d++)
                  SizedBox(
                    height: lineHeight,
                    child: Text('$d', style: style),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Re-exported tabular figures so callers do not need dart:ui.
abstract final class FaroMotionText {
  static const tabular = [FontFeature.tabularFigures()];

  /// Formats a day countdown with a stable width (e.g. `  7`).
  static String padDays(int days) => days.abs().toString().padLeft(math.max(2, days.abs().toString().length));
}
