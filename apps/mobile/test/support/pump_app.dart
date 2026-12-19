import 'package:faro/app.dart';
import 'package:faro/core/providers.dart';
import 'package:faro/design_system/theme.dart';
import 'package:faro/motion/motion_scope.dart';
import 'package:faro/rust_bridge/api/types.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'engine_fixtures.dart';
import 'fakes.dart';

/// `todayProvider` pinned to the fixture day.
class FixedToday extends Today {
  @override
  DateTime build() => kTestToday;
}

/// Everything a widget test may want to inspect after pumping.
class TestHarness {
  TestHarness(this.gateway);

  final FakeFaroGateway gateway;
  final biometrics = FakeBiometricService();
  final notifications = FakeNotificationService();
  final secureStore = FakeSecureStore();
  final files = FakeFileService();
  final links = FakeLinkService();
  final haptics = HapticRecorder();

  List<Override> get overrides => [
        gatewayProvider.overrideWithValue(gateway),
        biometricServiceProvider.overrideWithValue(biometrics),
        notificationServiceProvider.overrideWithValue(notifications),
        secureStoreProvider.overrideWithValue(secureStore),
        fileServiceProvider.overrideWithValue(files),
        linkServiceProvider.overrideWithValue(links),
        cameraEnabledProvider.overrideWithValue(false),
        todayProvider.overrideWith(FixedToday.new),
      ];
}

/// iPhone 15 Pro logical size (393×852 @3x).
void usePhoneSurface(WidgetTester tester, {Size logical = const Size(393, 852)}) {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = logical * 3;
  addTearDown(tester.view.reset);
}

/// Captures `HapticFeedback.vibrate` calls into [recorder].
void recordHaptics(WidgetTester tester, HapticRecorder recorder) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate') recorder.events.add(call.arguments as String? ?? 'default');
    return null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
}

/// Pumps the whole FARO app on [location] with fakes.
Future<TestHarness> pumpFaroApp(
  WidgetTester tester,
  EngineFixtures fx, {
  String location = '/radar',
  PreferencesDto? preferences,
  Size logicalSize = const Size(393, 852),
}) async {
  usePhoneSurface(tester, logical: logicalSize);
  final harness = TestHarness(
    FakeFaroGateway(fx, preferences: preferences ?? copyPreferences(fx.preferences, onboardingCompleted: true)),
  );
  recordHaptics(tester, harness.haptics);
  addTearDown(harness.files.cleanUp);
  await tester.pumpWidget(
    ProviderScope(
      overrides: harness.overrides,
      child: FaroApp(initialLocation: location, lockOnStart: false),
    ),
  );
  // Preferences future → router → first frames of springs/shaders.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 600));
  return harness;
}

/// Pumps a single widget inside the FARO theme + motion scope.
Future<void> pumpThemed(
  WidgetTester tester,
  Widget child, {
  bool dark = true,
  bool reduceMotion = false,
  bool haptics = true,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? FaroTheme.dark() : FaroTheme.light(),
      home: MotionScope(
        reduceMotionPreference: reduceMotion,
        hapticsEnabled: haptics,
        child: Scaffold(body: Center(child: child)),
      ),
    ),
  );
}

/// Advances time frame by frame (16 ms steps) so tickers and springs run like
/// on a real display (a single long pump only renders one frame).
Future<void> pumpFrames(WidgetTester tester, Duration duration) async {
  final steps = (duration.inMilliseconds / 16).ceil();
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// Scrolls until [finder] is built, then centres it in the viewport so the
/// pinned header and the floating dock cannot cover it when tapped.
Future<void> revealCentered(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
  await pumpFrames(tester, const Duration(milliseconds: 200));
}

/// Lets real file I/O started by the app finish: alternates between the real
/// event loop and test frames until [done] holds (or 5 seconds pass).
Future<void> pumpRealIo(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 16));
  }
}
