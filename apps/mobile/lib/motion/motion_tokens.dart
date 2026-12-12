import 'package:flutter/physics.dart';

/// Centralized physical constants. Every animation in FARO is a spring that
/// can be interrupted mid-flight while conserving the gesture velocity.
class FaroMotion {
  const FaroMotion._();

  static const snappy = SpringDescription(mass: 0.78, stiffness: 380, damping: 22);
  static const fluid = SpringDescription(mass: 0.95, stiffness: 240, damping: 26);
  static const heavy = SpringDescription(mass: 1.15, stiffness: 185, damping: 30);
  static const pop = SpringDescription(mass: 0.72, stiffness: 320, damping: 16);
  static const odometer = SpringDescription(mass: 0.85, stiffness: 260, damping: 24);

  static const Duration fast = Duration(milliseconds: 160);
  static const Duration normal = Duration(milliseconds: 260);
  static const Duration radarBreath = Duration(milliseconds: 5200);
  static const Duration laserSweep = Duration(milliseconds: 2200);

  /// Reduced-motion replacement: a short, clean opacity fade.
  static const Duration reducedFade = Duration(milliseconds: 150);

  static const double swipeCommitPx = 96.0;
  static const List<double> snoozeStepsPx = [-72.0, -132.0, -192.0]; // +1g, +3g, +7g
  static const List<int> snoozeDays = [1, 3, 7];

  /// Pressed scale of tactile surfaces.
  static const double pressedScale = 0.972;

  /// 120 Hz frame budget.
  static const Duration frameBudget = Duration(microseconds: 8333);

  /// Stagger steps.
  static const Duration digitStagger = Duration(milliseconds: 40);
  static const Duration heroStagger = Duration(milliseconds: 45);
  static const Duration chipStagger = Duration(milliseconds: 55);
  static const Duration barStagger = Duration(milliseconds: 28);

  /// All named springs (used by tests and the Motion Physics Lab).
  static const Map<String, SpringDescription> springs = {
    'snappy': snappy,
    'fluid': fluid,
    'heavy': heavy,
    'pop': pop,
    'odometer': odometer,
  };

  /// Spring from [from] to [to] that keeps the gesture [velocity] and rests
  /// exactly on the target, so settled content is never left at scale 0.9999.
  static SpringSimulation spring(SpringDescription description, double from, double to, [double velocity = 0]) =>
      SpringSimulation(description, from, to, velocity, snapToEnd: true);

  /// Damping ratio ζ = c / (2·√(k·m)); < 1 means a little overshoot.
  static double dampingRatio(SpringDescription s) =>
      s.damping / (2 * _sqrt(s.stiffness * s.mass));

  static double _sqrt(double v) {
    var x = v;
    var y = 1.0;
    while ((x - y).abs() > 1e-9) {
      x = (x + y) / 2;
      y = v / x;
    }
    return x;
  }
}
