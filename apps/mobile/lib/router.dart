import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'features/detail/item_detail_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/pulse/pulse_screen.dart';
import 'features/radar/radar_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/shell/home_shell.dart';
import 'features/vault/vault_screen.dart';

/// App routes: onboarding, 4 tabs in a stateful shell, item detail.
GoRouter buildRouter({required bool onboardingCompleted, String? initialLocation}) => GoRouter(
      initialLocation: initialLocation ?? (onboardingCompleted ? '/radar' : '/onboarding'),
      routes: [
        GoRoute(path: '/onboarding', builder: (context, state) => const OnboardingScreen()),
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => HomeShell(shell: shell),
          branches: [
            StatefulShellBranch(routes: [GoRoute(path: '/radar', builder: (context, state) => const RadarScreen())]),
            StatefulShellBranch(routes: [GoRoute(path: '/vault', builder: (context, state) => const VaultScreen())]),
            StatefulShellBranch(routes: [GoRoute(path: '/pulse', builder: (context, state) => const PulseScreen())]),
            StatefulShellBranch(routes: [GoRoute(path: '/settings', builder: (context, state) => const SettingsScreen())]),
          ],
        ),
        GoRoute(
          path: '/item/:id',
          pageBuilder: (context, state) {
            final id = int.tryParse(state.pathParameters['id'] ?? '') ?? -1;
            return CustomTransitionPage<void>(
              key: state.pageKey,
              transitionDuration: const Duration(milliseconds: 420),
              reverseTransitionDuration: const Duration(milliseconds: 320),
              child: ItemDetailScreen(itemId: id),
              transitionsBuilder: (context, animation, secondary, child) {
                final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
                return FadeTransition(
                  opacity: curved,
                  child: SlideTransition(
                    position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(curved),
                    child: child,
                  ),
                );
              },
            );
          },
        ),
      ],
    );
