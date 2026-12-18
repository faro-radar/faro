import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../design_system/theme.dart';
import '../design_system/tokens.dart';
import '../rust_bridge/api/types.dart';
import 'motion_scope.dart';
import 'motion_tokens.dart';
import 'shader_programs.dart';

/// Arc geometry mirrored from `shaders/horizon_radar.frag`, so nodes painted
/// in Dart sit exactly on the horizon drawn by the GPU.
abstract final class HorizonGeometry {
  static double peakY(double collapse) => ui.lerpDouble(0.60, 0.80, collapse)!;
  static double radius(double collapse) => ui.lerpDouble(1.55, 9.0, collapse * collapse)!;

  /// Point on the arc at horizontal fraction [x01] (0..1), in local pixels.
  static Offset arcPoint(Size size, double collapse, double x01) {
    final aspect = size.width / math.max(size.height, 1);
    final qx = (x01 - 0.5) * aspect;
    final r = radius(collapse);
    final cy = peakY(collapse) + r;
    final y = cy - math.sqrt(math.max(r * r - qx * qx, 0));
    return Offset(x01 * size.width, y * size.height);
  }

  /// Node center for a packed radar node `[t, lane, status, weight]`.
  static Offset nodePosition(Size size, double collapse, double t, double lane) {
    final x01 = 0.07 + t.clamp(0.0, 1.0) * 0.86;
    final onArc = arcPoint(size, collapse, x01);
    final lift = lane * size.height * 0.22 * (1 - collapse);
    return onArc.translate(0, -lift - 2);
  }

  /// Beam direction (radians) used by the shader at [timeSeconds].
  static double beamAngle(double timeSeconds, bool fullMotion) =>
      fullMotion ? timeSeconds * 0.42 : -0.62 * math.pi;
}

/// Decoded radar node (from the packed Float32List coming from Rust).
@immutable
class RadarNode {
  const RadarNode({required this.itemId, required this.t, required this.lane, required this.status, required this.weight});

  final int itemId;
  final double t;
  final double lane;
  final HorizonStatusDto status;
  final double weight;

  static HorizonStatusDto statusFromCode(double code) => switch (code.round()) {
        0 => HorizonStatusDto.calm,
        1 => HorizonStatusDto.approaching,
        2 => HorizonStatusDto.actionWindow,
        3 => HorizonStatusDto.urgent,
        4 => HorizonStatusDto.expired,
        _ => HorizonStatusDto.resolved,
      };

  /// Unpacks `[t, lane, status, weight] × n` + parallel item ids.
  static List<RadarNode> unpack(Float32List packed, List<int> ids) => [
        for (var i = 0; i * 4 + 3 < packed.length && i < ids.length; i++)
          RadarNode(
            itemId: ids[i],
            t: packed[i * 4],
            lane: packed[i * 4 + 1],
            status: statusFromCode(packed[i * 4 + 2]),
            weight: packed[i * 4 + 3],
          ),
      ];
}

/// Living Horizon: GLSL arc + beacon + rotating beam (GPU) with tappable,
/// draggable deadline nodes (Dart). `collapse` comes from the scroll position
/// through a [ValueListenable]: scrolling never rebuilds the widget tree.
class HorizonRadarCanvas extends StatefulWidget {
  const HorizonRadarCanvas({
    super.key,
    required this.collapse,
    required this.nodes,
    required this.tone,
    this.onNodeTap,
    this.onNodeFocus,
    this.semanticsLabel,
  });

  final ValueListenable<double> collapse;
  final List<RadarNode> nodes;
  final HorizonStatusDto tone;
  final ValueChanged<int>? onNodeTap;
  final ValueChanged<int?>? onNodeFocus;
  final String? semanticsLabel;

  @override
  State<HorizonRadarCanvas> createState() => _HorizonRadarCanvasState();
}

class _HorizonRadarCanvasState extends State<HorizonRadarCanvas> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<double> _time = ValueNotifier(0);
  final ValueNotifier<int?> _focused = ValueNotifier(null);
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) => _time.value = elapsed.inMicroseconds / 1e6);
    final program = FaroShaders.cached(FaroShaderAssets.horizonRadar);
    if (program != null) {
      _shader = program.fragmentShader();
    } else {
      FaroShaders.load(FaroShaderAssets.horizonRadar).then((p) {
        if (mounted) setState(() => _shader = p.fragmentShader());
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MotionScope.reduceMotion(context);
    if (reduce && _ticker.isActive) _ticker.stop();
    if (!reduce && !_ticker.isActive) _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    _focused.dispose();
    _shader?.dispose();
    super.dispose();
  }

  int? _hitTest(Offset local, Size size) {
    final collapse = widget.collapse.value;
    int? best;
    var bestDistance = 28.0;
    for (final node in widget.nodes) {
      final p = HorizonGeometry.nodePosition(size, collapse, node.t, node.lane);
      final distance = (p - local).distance;
      if (distance < bestDistance) {
        bestDistance = distance;
        best = node.itemId;
      }
    }
    return best;
  }

  void _focus(int? id) {
    if (id == _focused.value) return;
    if (id != null) Haptics.selection(context);
    _focused.value = id;
    widget.onNodeFocus?.call(id);
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final fullMotion = !MotionScope.reduceMotion(context);
    return Semantics(
      label: widget.semanticsLabel,
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) {
                final id = _hitTest(d.localPosition, size);
                if (id != null) {
                  Haptics.selection(context);
                  widget.onNodeTap?.call(id);
                }
              },
              onHorizontalDragUpdate: (d) => _focus(_hitTest(d.localPosition, size)),
              onHorizontalDragEnd: (_) => _focus(null),
              child: CustomPaint(
                size: size,
                painter: _HorizonPainter(
                  shader: _shader,
                  time: _time,
                  collapse: widget.collapse,
                  focused: _focused,
                  nodes: widget.nodes,
                  palette: palette,
                  tone: palette.statusColor(widget.tone),
                  fullMotion: fullMotion,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _HorizonPainter extends CustomPainter {
  _HorizonPainter({
    required this.shader,
    required this.time,
    required this.collapse,
    required this.focused,
    required this.nodes,
    required this.palette,
    required this.tone,
    required this.fullMotion,
  }) : super(repaint: Listenable.merge([time, collapse, focused]));

  final ui.FragmentShader? shader;
  final ValueListenable<double> time;
  final ValueListenable<double> collapse;
  final ValueListenable<int?> focused;
  final List<RadarNode> nodes;
  final FaroPalette palette;
  final Color tone;
  final bool fullMotion;

  @override
  void paint(Canvas canvas, Size size) {
    final c = collapse.value.clamp(0.0, 1.0);
    final t = time.value;
    final s = shader;
    if (s != null) {
      HorizonRadarUniforms.apply(
        s,
        size: size,
        timeSeconds: t,
        collapse: c,
        tone: tone,
        beacon: palette.beacon,
        background: palette.isDark ? const Color(0xFF1E8A86) : const Color(0xFF8BD46E),
        fullMotion: fullMotion,
      );
      canvas.drawRect(Offset.zero & size, Paint()..shader = s);
    }

    // Beam angle mirrored from the shader: nodes light up as the beam passes.
    final beacon = Offset(size.width / 2, (HorizonGeometry.peakY(c) - 0.015) * size.height);
    final beam = HorizonGeometry.beamAngle(t, fullMotion);
    final breath = fullMotion ? 0.5 + 0.5 * math.sin(t * 2 * math.pi / (FaroMotion.radarBreath.inMilliseconds / 1000)) : 1.0;

    for (final node in nodes) {
      final p = HorizonGeometry.nodePosition(size, c, node.t, node.lane);
      final color = palette.statusColor(node.status);
      final angle = math.atan2(p.dy - beacon.dy, p.dx - beacon.dx);
      final delta = ((angle - beam + math.pi) % (2 * math.pi) - math.pi).abs();
      final lit = (1 - (delta / 0.34)).clamp(0.0, 1.0);
      final isFocused = focused.value == node.itemId;
      final pressing = node.status == HorizonStatusDto.urgent || node.status == HorizonStatusDto.expired;
      final baseRadius = (3.2 + 2.2 * node.weight) * (1 - 0.35 * c) * (isFocused ? 1.45 : 1);
      final haloRadius = baseRadius * (2.4 + (pressing ? breath * 1.4 : 0.6) + lit * 1.2);
      canvas.drawCircle(p, haloRadius, Paint()..color = color.withValues(alpha: 0.10 + 0.16 * lit + (isFocused ? 0.2 : 0)));
      // Aero bubble node: white rim, status fill, specular dot.
      canvas.drawCircle(p, baseRadius + 1.4, Paint()..color = Colors.white.withValues(alpha: palette.isDark ? 0.55 : 0.92));
      canvas.drawCircle(p, baseRadius, Paint()..color = color);
      canvas.drawCircle(p.translate(-baseRadius * 0.32, -baseRadius * 0.36), baseRadius * 0.34, Paint()..color = Colors.white.withValues(alpha: 0.7));
      if (isFocused || lit > 0.6) {
        canvas.drawCircle(
          p,
          baseRadius + 3.5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = color.withValues(alpha: 0.75),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_HorizonPainter oldDelegate) =>
      oldDelegate.nodes != nodes || oldDelegate.tone != tone || oldDelegate.palette != palette || oldDelegate.shader != shader;
}
