import 'dart:async';
import 'dart:typed_data';

import 'package:faro/motion/biometric_curtain.dart';
import 'package:faro/motion/dual_zone_bar.dart';
import 'package:faro/motion/horizon_radar.dart';
import 'package:faro/motion/motion_tokens.dart';
import 'package:faro/motion/rolling_number.dart';
import 'package:faro/motion/swipeable_radar_card.dart';
import 'package:faro/motion/tactile_pressable.dart';
import 'package:faro/motion/wallet_card_stack.dart';
import 'package:faro/rust_bridge/api/types.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fakes.dart';
import '../support/pump_app.dart';

void main() {
  group('RollingNumber', () {
    testWidgets('renders every glyph and settles on the new value', (tester) async {
      var text = '€ 24,90';
      late StateSetter setOuter;
      await pumpThemed(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            setOuter = setState;
            return RollingNumber(text: text, style: const TextStyle(fontSize: 20));
          },
        ),
      );
      expect(find.bySemanticsLabel('€ 24,90'), findsOneWidget);
      setOuter(() => text = '€ 39,90');
      await pumpFrames(tester, const Duration(milliseconds: 60));
      // Mid-flight: columns are travelling, semantics already announce the target.
      expect(find.bySemanticsLabel('€ 39,90'), findsOneWidget);
      await pumpFrames(tester, const Duration(milliseconds: 1500));
      final glyphs = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).toList();
      expect(glyphs, containsAll(['€', ',']));
      // Settled: each column shows exactly its digit of 39,90.
      final lineHeight = tester.getSize(find.byType(RollingNumber)).height;
      final columns = find.descendant(of: find.byType(RollingNumber), matching: find.byType(Transform));
      final shown = tester.widgetList<Transform>(columns).map((t) => -t.transform.getTranslation().y / lineHeight).toList();
      expect(shown, hasLength(4));
      for (final (index, digit) in [3, 9, 9, 0].indexed) {
        expect(shown[index], closeTo(digit, 0.01));
      }
    });

    testWidgets('tightens the space after the euro sign', (tester) async {
      Future<double> widthWith(double? wordSpacing) async {
        await pumpThemed(tester, RollingNumber(text: '€ 5', style: TextStyle(fontSize: 20, wordSpacing: wordSpacing)));
        return tester.getSize(find.byType(RollingNumber)).width;
      }

      final loose = await widthWith(null);
      expect(await widthWith(-6), closeTo(loose - 6, 0.01));
    });

    testWidgets('uses tabular figures for stable width', (tester) async {
      await pumpThemed(tester, const RollingNumber(text: '1234', style: TextStyle(fontSize: 18)));
      final texts = tester.widgetList<Text>(find.byType(Text));
      expect(texts.every((t) => t.style?.fontFeatures?.any((f) => f.feature == 'tnum') ?? false), isTrue);
    });
  });

  group('DualZoneProgressBar', () {
    testWidgets('exposes progress semantics and clamps inputs', (tester) async {
      await pumpThemed(
        tester,
        const SizedBox(
          width: 300,
          child: DualZoneProgressBar(progress: 0.62, actionZoneStart: 0.7, statusColor: Color(0xFFFF6B4A)),
        ),
      );
      await pumpFrames(tester, const Duration(milliseconds: 400));
      expect(find.bySemanticsLabel(RegExp(r'Avanzamento ciclo 62%, finestra d.azione dal 70%')), findsOneWidget);
      await pumpThemed(
        tester,
        const SizedBox(
          width: 300,
          child: DualZoneProgressBar(progress: 1.7, actionZoneStart: -2, statusColor: Color(0xFFFF6B4A)),
        ),
      );
      await pumpFrames(tester, const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
    });
  });

  group('SwipeableRadarCard', () {
    Future<(List<String>, HapticRecorder)> pumpCard(WidgetTester tester) async {
      final events = <String>[];
      final haptics = HapticRecorder();
      recordHaptics(tester, haptics);
      await pumpThemed(
        tester,
        SizedBox(
          width: 360,
          child: SwipeableRadarCard(
            onCommitRight: () => events.add('commit'),
            onSnooze: (days) => events.add('snooze:$days'),
            child: const SizedBox(height: 120, width: 360, child: ColoredBox(color: Color(0xFF12161C))),
          ),
        ),
      );
      return (events, haptics);
    }

    test('rubber-bands beyond the commit and snooze limits', () {
      expect(SwipeableRadarCardState.resist(50), 50);
      expect(SwipeableRadarCardState.resist(196), closeTo(96 + 100 * 0.35, 1e-9));
      expect(SwipeableRadarCardState.resist(-292), closeTo(-192 - 100 * 0.35, 1e-9));
    });

    testWidgets('a short right swipe springs back without committing', (tester) async {
      final (events, haptics) = await pumpCard(tester);
      final gesture = await tester.startGesture(tester.getCenter(find.byType(SwipeableRadarCard)));
      for (var i = 0; i < 6; i++) {
        await gesture.moveBy(const Offset(10, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await pumpFrames(tester, const Duration(milliseconds: 100));
      await pumpFrames(tester, const Duration(milliseconds: 700));
      expect(events, isEmpty);
      expect(haptics.count('HapticFeedbackType.mediumImpact'), 0);
      final state = tester.state<SwipeableRadarCardState>(find.byType(SwipeableRadarCard));
      expect(state.offset.abs(), lessThan(1));
    });

    testWidgets('crossing 96 px fires exactly one medium haptic and commits', (tester) async {
      final (events, haptics) = await pumpCard(tester);
      final gesture = await tester.startGesture(tester.getCenter(find.byType(SwipeableRadarCard)));
      for (var i = 0; i < 12; i++) {
        await gesture.moveBy(const Offset(14, 0));
        await tester.pump(const Duration(milliseconds: 8));
      }
      await gesture.up();
      await pumpFrames(tester, const Duration(milliseconds: 600));
      expect(events, ['commit']);
      expect(haptics.count('HapticFeedbackType.mediumImpact'), 1);
    });

    testWidgets('left swipe crosses magnetic notches with selection clicks', (tester) async {
      final (events, haptics) = await pumpCard(tester);
      final gesture = await tester.startGesture(tester.getCenter(find.byType(SwipeableRadarCard)));
      for (var i = 0; i < 14; i++) {
        await gesture.moveBy(const Offset(-10, 0));
        await tester.pump(const Duration(milliseconds: 8));
      }
      final state = tester.state<SwipeableRadarCardState>(find.byType(SwipeableRadarCard));
      expect(state.notch, 1, reason: '-140 px is past the +3g notch (-132 px)');
      await gesture.up();
      await pumpFrames(tester, const Duration(milliseconds: 600));
      expect(events, ['snooze:3']);
      expect(haptics.count('HapticFeedbackType.selectionClick'), greaterThanOrEqualTo(2));
    });
  });

  group('TactilePressable', () {
    testWidgets('springs to 0.972 with a light haptic and back to 1.0', (tester) async {
      final haptics = HapticRecorder();
      recordHaptics(tester, haptics);
      var taps = 0;
      await pumpThemed(
        tester,
        TactilePressable(onTap: () => taps++, child: const SizedBox(width: 120, height: 60, child: ColoredBox(color: Color(0xFF1A2029)))),
      );
      final gesture = await tester.startGesture(tester.getCenter(find.byType(TactilePressable)));
      await pumpFrames(tester, const Duration(milliseconds: 400));
      Transform transform() => tester.widget<Transform>(find.descendant(of: find.byType(TactilePressable), matching: find.byType(Transform)).first);
      expect(transform().transform.storage[0], closeTo(FaroMotion.pressedScale, 0.01));
      expect(haptics.count('HapticFeedbackType.lightImpact'), 1);
      await gesture.up();
      await pumpFrames(tester, const Duration(milliseconds: 600));
      expect(transform().transform.storage[0], closeTo(1.0, 0.005));
      expect(taps, 1);
    });

    testWidgets('guarantees a 44×44 touch target', (tester) async {
      await pumpThemed(tester, TactilePressable(onTap: () {}, child: const SizedBox(width: 10, height: 10)));
      final size = tester.getSize(find.byType(TactilePressable));
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
    });
  });

  group('WalletCardStack', () {
    testWidgets('fans out on header tap and folds back', (tester) async {
      await pumpThemed(
        tester,
        SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: WalletCardStack(
              title: 'Documenti',
              accent: const Color(0xFF60A5FA),
              icon: Icons.badge,
              cards: [for (var i = 0; i < 4; i++) SizedBox(height: 104, child: ColoredBox(color: Color(0xFF12161C + i)))],
            ),
          ),
        ),
      );
      final stack = find.byType(WalletCardStack);
      final collapsed = tester.getSize(stack).height;
      await tester.tap(find.text('Documenti'));
      await pumpFrames(tester, const Duration(milliseconds: 900));
      final expanded = tester.getSize(stack).height;
      expect(tester.state<WalletCardStackState>(stack).expanded, isTrue);
      expect(expanded, greaterThan(collapsed + 150));
      await tester.tap(find.text('Documenti'));
      await pumpFrames(tester, const Duration(milliseconds: 900));
      expect(tester.getSize(stack).height, closeTo(collapsed, 2));
    });
  });

  group('BiometricCurtain', () {
    testWidgets('covers on inactive and uncovers on resume when unlocked', (tester) async {
      await pumpThemed(
        tester,
        BiometricCurtain(lockEnabled: false, authenticate: () async => true, child: const Text('dati privati')),
      );
      final state = tester.state<BiometricCurtainState>(find.byType(BiometricCurtain));
      expect(state.covered, isFalse);
      state.didChangeAppLifecycleState(AppLifecycleState.inactive);
      await tester.pump();
      expect(state.covered, isTrue);
      state.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await pumpFrames(tester, const Duration(milliseconds: 400));
      expect(state.covered, isFalse);
    });

    testWidgets('locks, shakes on failure and opens on success', (tester) async {
      var allow = false;
      var attempts = 0;
      await pumpThemed(
        tester,
        BiometricCurtain(
          lockEnabled: true,
          lockOnStart: false,
          authenticate: () async {
            attempts++;
            return allow;
          },
          child: const Text('dati privati'),
        ),
      );
      final state = tester.state<BiometricCurtainState>(find.byType(BiometricCurtain));
      state.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump();
      expect(state.locked, isTrue);
      state.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await pumpFrames(tester, const Duration(milliseconds: 600));
      expect(attempts, 1);
      expect(state.locked, isTrue, reason: 'failed biometrics keep the vault locked');
      allow = true;
      await tester.tap(find.bySemanticsLabel('Sblocca FARO con la biometria'));
      await pumpFrames(tester, const Duration(milliseconds: 800));
      expect(state.locked, isFalse);
      expect(state.covered, isFalse);
    });

    testWidgets('a system prompt that pauses the app asks only once', (tester) async {
      var attempts = 0;
      late Completer<bool> prompt;
      await pumpThemed(
        tester,
        BiometricCurtain(
          lockEnabled: true,
          lockOnStart: false,
          authenticate: () {
            attempts++;
            prompt = Completer<bool>();
            return prompt.future;
          },
          child: const Text('dati privati'),
        ),
      );
      final state = tester.state<BiometricCurtainState>(find.byType(BiometricCurtain));
      state.didChangeAppLifecycleState(AppLifecycleState.paused);
      state.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      expect(attempts, 1);
      // Device PIN screen on top of the app, then back with a success.
      state.didChangeAppLifecycleState(AppLifecycleState.inactive);
      state.didChangeAppLifecycleState(AppLifecycleState.paused);
      prompt.complete(true);
      await tester.pump();
      state.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await pumpFrames(tester, const Duration(milliseconds: 800));
      expect(attempts, 1, reason: 'the prompt itself must not re-lock the vault');
      expect(state.locked, isFalse);
      expect(state.covered, isFalse);
    });

    testWidgets('leaving while the padlock opens keeps the vault locked', (tester) async {
      await pumpThemed(
        tester,
        BiometricCurtain(lockEnabled: true, lockOnStart: false, authenticate: () async => true, child: const Text('dati privati')),
      );
      final state = tester.state<BiometricCurtainState>(find.byType(BiometricCurtain));
      state.didChangeAppLifecycleState(AppLifecycleState.paused);
      state.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await pumpFrames(tester, const Duration(milliseconds: 120));
      state.didChangeAppLifecycleState(AppLifecycleState.paused);
      await pumpFrames(tester, const Duration(milliseconds: 800));
      expect(state.locked, isTrue);
      expect(state.covered, isTrue);
    });

    testWidgets('the curtain hides the content from screen readers', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpThemed(
        tester,
        BiometricCurtain(lockEnabled: false, authenticate: () async => true, child: const Text('dati privati')),
      );
      // Queries the live semantics tree: what VoiceOver / TalkBack would read.
      expect(find.semantics.byLabel('dati privati'), findsOne);
      tester.state<BiometricCurtainState>(find.byType(BiometricCurtain)).didChangeAppLifecycleState(AppLifecycleState.inactive);
      await pumpFrames(tester, const Duration(milliseconds: 400));
      expect(find.semantics.byLabel('dati privati'), findsNothing);
      expect(find.semantics.byLabel(RegExp('Contenuto nascosto per la privacy')), findsOne);
      handle.dispose();
    });
  });

  group('Horizon radar geometry', () {
    test('arc peak sits at the centre and is symmetric', () {
      const size = Size(400, 300);
      final peak = HorizonGeometry.arcPoint(size, 0, 0.5);
      expect(peak.dy, closeTo(HorizonGeometry.peakY(0) * 300, 1e-6));
      final left = HorizonGeometry.arcPoint(size, 0, 0.1);
      final right = HorizonGeometry.arcPoint(size, 0, 0.9);
      expect(left.dy, closeTo(right.dy, 1e-6));
      expect(left.dy, greaterThan(peak.dy), reason: 'edges curve down');
    });

    test('collapsing flattens the arc into a horizon bar', () {
      const size = Size(400, 300);
      double sag(double c) => HorizonGeometry.arcPoint(size, c, 0.05).dy - HorizonGeometry.arcPoint(size, c, 0.5).dy;
      expect(sag(1), lessThan(sag(0) * 0.25));
    });

    test('unpacks Rust Float32 radar buffers', () {
      final nodes = RadarNode.unpack(Float32List.fromList([0.1, 0.3, 3, 1.4, 0.8, 0.5, 0, 0.7]), [7, 9]);
      expect(nodes, hasLength(2));
      expect(nodes.first.itemId, 7);
      expect(nodes.first.status, HorizonStatusDto.urgent);
      expect(nodes.last.status, HorizonStatusDto.calm);
    });
  });
}
