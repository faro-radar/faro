import 'package:faro/motion/motion_tokens.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FaroMotion spring constants', () {
    test('match the motion bible exactly', () {
      void expectSpring(SpringDescription s, double m, double k, double c) {
        expect(s.mass, m);
        expect(s.stiffness, k);
        expect(s.damping, c);
      }

      expectSpring(FaroMotion.snappy, 0.78, 380, 22);
      expectSpring(FaroMotion.fluid, 0.95, 240, 26);
      expectSpring(FaroMotion.heavy, 1.15, 185, 30);
      expectSpring(FaroMotion.pop, 0.72, 320, 16);
      expectSpring(FaroMotion.odometer, 0.85, 260, 24);
      expect(FaroMotion.swipeCommitPx, 96.0);
      expect(FaroMotion.snoozeStepsPx, [-72.0, -132.0, -192.0]);
      expect(FaroMotion.radarBreath, const Duration(milliseconds: 5200));
      expect(FaroMotion.laserSweep, const Duration(milliseconds: 2200));
    });

    test('120 Hz frame budget is 8.3 ms', () {
      expect(FaroMotion.frameBudget.inMicroseconds / 1000, closeTo(8.33, 0.01));
    });

    test('damping ratios: lively springs underdamped, heavy ~critical; all settle within a second', () {
      for (final entry in FaroMotion.springs.entries) {
        final ratio = FaroMotion.dampingRatio(entry.value);
        if (entry.key == 'heavy') {
          expect(ratio, inInclusiveRange(1.0, 1.1), reason: 'heavy never overshoots (ζ=$ratio)');
        } else {
          expect(ratio, inExclusiveRange(0.4, 1.0), reason: '${entry.key} ζ=$ratio');
        }
        final sim = SpringSimulation(entry.value, 0, 1, 0, tolerance: const Tolerance(distance: 0.002, velocity: 0.02));
        expect(sim.isDone(1.0), isTrue, reason: '${entry.key} must settle within 1 s');
      }
    });

    test('pop overshoots more than heavy (personality of each spring)', () {
      double peak(SpringDescription s) {
        final sim = SpringSimulation(s, 0, 1, 0);
        var max = 0.0;
        for (var t = 0.0; t < 1.0; t += 0.004) {
          if (sim.x(t) > max) max = sim.x(t);
        }
        return max;
      }

      expect(peak(FaroMotion.pop), greaterThan(peak(FaroMotion.heavy)));
      expect(peak(FaroMotion.pop), greaterThan(1.05));
      expect(peak(FaroMotion.heavy), lessThan(1.12));
    });

    test('springs conserve gesture velocity (interruptible)', () {
      final still = SpringSimulation(FaroMotion.snappy, 0.5, 0, 0);
      final flung = SpringSimulation(FaroMotion.snappy, 0.5, 0, -6);
      expect(flung.x(0.02), lessThan(still.x(0.02)));
      expect(flung.dx(0), -6);
    });
  });
}
