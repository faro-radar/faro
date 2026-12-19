import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'core/providers.dart';
import 'design_system/aero.dart';
import 'design_system/theme.dart';
import 'motion/biometric_curtain.dart';
import 'motion/motion_scope.dart';
import 'router.dart';

/// Root widget: theme (Aero Cielo / Notte / system), motion &
/// haptics policy, biometric privacy curtain, day rollover and notification
/// rescheduling.
class FaroApp extends ConsumerStatefulWidget {
  const FaroApp({super.key, this.initialLocation, this.lockOnStart = true});

  /// Test hook to start on a given route.
  final String? initialLocation;
  final bool lockOnStart;

  @override
  ConsumerState<FaroApp> createState() => _FaroAppState();
}

class _FaroAppState extends ConsumerState<FaroApp> with WidgetsBindingObserver {
  GoRouter? _router;
  Timer? _rescheduleDebounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (ref.read(todayProvider.notifier).refresh()) {
      unawaited(ref.read(gatewayProvider).setToday(ref.read(todayProvider)));
    }
  }

  void _scheduleNotifications() {
    _rescheduleDebounce?.cancel();
    _rescheduleDebounce = Timer(const Duration(seconds: 2), () async {
      final prefs = ref.read(preferencesProvider).value;
      if (prefs == null || !prefs.notificationsEnabled || !prefs.onboardingCompleted) return;
      try {
        final plan = await ref.read(gatewayProvider).notificationPlan(DateTime.now());
        await ref.read(notificationServiceProvider).reschedule(plan);
      } on Object {
        // Notifications are best-effort: the Radar remains the source of truth.
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _rescheduleDebounce?.cancel();
    _router?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(preferencesProvider);
    ref.listen(horizonProvider, (_, next) {
      if (next.hasValue) _scheduleNotifications();
    });
    final p = prefs.value;
    // Wait for the lock flag too: content must never flash before the curtain.
    final lock = ref.watch(biometricLockProvider);
    if (p == null || (!lock.hasValue && !lock.hasError)) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: FaroTheme.light(),
        home: const Scaffold(backgroundColor: Color(0xFFDDF1FC), body: Center(child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }
    final router = _router ??= buildRouter(onboardingCompleted: p.onboardingCompleted, initialLocation: widget.initialLocation);
    final choice = FaroThemeChoice.fromCode(p.theme);
    return MaterialApp.router(
      title: 'FARO',
      debugShowCheckedModeBanner: false,
      theme: FaroTheme.light(),
      darkTheme: FaroTheme.dark(),
      themeMode: choice.mode,
      routerConfig: router,
      builder: (context, child) => MotionScope(
        reduceMotionPreference: p.reduceMotion,
        hapticsEnabled: p.hapticsEnabled,
        child: BiometricCurtain(
          lockEnabled: lock.value ?? p.biometricEnabled,
          lockOnStart: widget.lockOnStart,
          authenticate: () => ref.read(biometricServiceProvider).authenticate('Sblocca FARO'),
          // One Aero sky behind every route; pages are transparent glass.
          child: Stack(
            children: [
              const Positioned.fill(child: AeroSky()),
              // On tablets the app keeps a readable column, centred under a
              // full-width sky, as iPad apps do for lists.
              LayoutBuilder(
                builder: (context, constraints) => constraints.maxWidth <= 840
                    ? child ?? const SizedBox.shrink()
                    : Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: child)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
