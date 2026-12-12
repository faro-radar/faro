import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/providers.dart';
import '../../design_system/components.dart';
import '../../design_system/theme.dart';
import '../../design_system/tokens.dart';
import '../../motion/dual_zone_bar.dart';
import '../../motion/horizon_radar.dart';
import '../../motion/motion_scope.dart';
import '../../rust_bridge/api/types.dart';

/// Three essential, skippable slides: live radar, Dual-Zone Action Window on a
/// Promo Cliff, and the local-first promise with permissions + demo choice.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final PageController _pages = PageController();
  final ValueNotifier<double> _flatHorizon = ValueNotifier(0);
  int _page = 0;
  bool _finishing = false;

  @override
  void dispose() {
    _pages.dispose();
    _flatHorizon.dispose();
    super.dispose();
  }

  Future<void> _finish({required bool keepDemo}) async {
    if (_finishing) return;
    setState(() => _finishing = true);
    final gateway = ref.read(gatewayProvider);
    if (!keepDemo) await gateway.clearAll();
    await ref.read(preferencesProvider.notifier).set('onboardingCompleted', true);
    if (mounted) context.go('/radar');
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final horizon = ref.watch(horizonProvider).value;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: FaroSpace.x4, vertical: FaroSpace.x2),
              child: Row(
                children: [
                  Text('FARO', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 6, color: palette.ink(palette.beaconGold))),
                  const Spacer(),
                  TextButton(onPressed: () => _finish(keepDemo: true), child: const Text('Salta')),
                ],
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pages,
                onPageChanged: (p) {
                  Haptics.selection(context);
                  setState(() => _page = p);
                },
                children: [
                  _Slide(
                    title: 'Illumina ciò che conta,\nprima che scada.',
                    body: 'Il Radar mette ogni scadenza sull\'orizzonte. Trascina il dito sui punti: sono i tuoi 12 esempi reali, calcolati dal motore Rust.',
                    visual: SizedBox(
                      height: 260,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(FaroRadius.card),
                        child: HorizonRadarCanvas(
                          collapse: _flatHorizon,
                          nodes: horizon == null ? const [] : RadarNode.unpack(horizon.radarNodes, horizon.radarItemIds.inner),
                          tone: horizon?.tone ?? HorizonStatusDto.calm,
                          semanticsLabel: 'Anteprima del radar',
                        ),
                      ),
                    ),
                  ),
                  _Slide(
                    title: 'Finestre d\'Azione,\nnon promemoria.',
                    body: 'Non ti diciamo solo quando scade: ti mostriamo da quando conviene agire. Qui la fibra passa da € 24,90 a € 39,90.',
                    visual: _PromoCliffDemo(active: _page == 1),
                  ),
                  const _Slide(
                    title: '100% tuo.\n100% locale.',
                    body: 'Database SQLite sul telefono, backup cifrati Argon2id + AES-256-GCM, blocco biometrico. Zero login, zero banche collegate, zero tracking.',
                    visual: _PermissionsPanel(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(FaroSpace.x5, FaroSpace.x2, FaroSpace.x5, FaroSpace.x5),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < 3; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 240),
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          width: i == _page ? 22 : 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: i == _page ? palette.beaconGold : palette.borderHairline,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: FaroSpace.x5),
                  if (_page < 2)
                    FaroButton(
                      label: 'Avanti',
                      icon: LucideIcons.arrowRight,
                      expand: true,
                      onPressed: () => _pages.nextPage(duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic),
                    )
                  else ...[
                    FaroButton(
                      label: 'Esplora con 12 esempi reali',
                      icon: LucideIcons.sparkles,
                      expand: true,
                      onPressed: _finishing ? null : () => _finish(keepDemo: true),
                    ),
                    const SizedBox(height: FaroSpace.x3),
                    FaroButton(
                      label: 'Parti da zero',
                      kind: FaroButtonKind.secondary,
                      expand: true,
                      onPressed: _finishing ? null : () => _finish(keepDemo: false),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Slide extends StatelessWidget {
  const _Slide({required this.title, required this.body, required this.visual});

  final String title;
  final String body;
  final Widget visual;

  @override
  Widget build(BuildContext context) {
    // Centred when it fits, scrollable with large text sizes.
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: FaroSpace.x5, vertical: FaroSpace.x4),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight - FaroSpace.x8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              visual,
              const SizedBox(height: FaroSpace.x8),
              Semantics(header: true, child: Text(title, style: Theme.of(context).textTheme.displayMedium)),
              const SizedBox(height: FaroSpace.x3),
              Text(body, style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: FaroPalette.of(context).textSecondary)),
            ],
          ),
        ),
      ),
    );
  }
}

class _PromoCliffDemo extends StatelessWidget {
  const _PromoCliffDemo({required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final color = palette.statusColor(HorizonStatusDto.actionWindow);
    return FaroSurface(
      padding: const EdgeInsets.all(FaroSpace.x5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.wifi, color: FaroCategoryColors.contract),
              const SizedBox(width: FaroSpace.x3),
              Expanded(child: Text('Fibra Fastweb', style: Theme.of(context).textTheme.titleMedium)),
              const StatusPill(status: HorizonStatusDto.actionWindow, label: 'Finestra aperta'),
            ],
          ),
          const SizedBox(height: FaroSpace.x5),
          DualZoneProgressBar(
            key: ValueKey(active),
            progress: active ? 0.82 : 0.0,
            actionZoneStart: 0.66,
            statusColor: color,
            height: 14,
            showTodayLabel: true,
          ),
          const SizedBox(height: FaroSpace.x4),
          Row(
            children: [
              Text(FaroFormat.money(2490), style: TextStyle(fontFamily: 'JetBrainsMono', color: palette.textSecondary, fontWeight: FontWeight.w600)),
              const SizedBox(width: FaroSpace.x2),
              Icon(LucideIcons.arrowRight, size: 16, color: color),
              const SizedBox(width: FaroSpace.x2),
              Text(FaroFormat.money(3990), style: TextStyle(fontFamily: 'JetBrainsMono', color: palette.ink(color), fontWeight: FontWeight.w700)),
              const Spacer(),
              Text('+€ 180/anno', style: TextStyle(fontFamily: 'JetBrainsMono', color: palette.ink(color), fontWeight: FontWeight.w700, fontSize: 12)),
            ],
          ),
        ],
      ),
    );
  }
}

class _PermissionsPanel extends ConsumerStatefulWidget {
  const _PermissionsPanel();

  @override
  ConsumerState<_PermissionsPanel> createState() => _PermissionsPanelState();
}

class _PermissionsPanelState extends ConsumerState<_PermissionsPanel> {
  bool? _notifications;
  bool? _biometrics;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    Widget row(IconData icon, String title, String subtitle, bool? granted, Future<void> Function() onTap) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon, color: palette.beaconGold),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: granted == null
              ? TextButton(onPressed: onTap, child: const Text('Consenti'))
              : Icon(granted ? LucideIcons.circleCheck : LucideIcons.circleX, color: granted ? palette.statusCalm : palette.textSecondary),
        );
    return FaroSurface(
      child: Column(
        children: [
          row(LucideIcons.bellRing, 'Notifiche', 'Avvisi all\'apertura delle Finestre d\'Azione', _notifications, () async {
            final ok = await ref.read(notificationServiceProvider).requestPermission();
            await ref.read(preferencesProvider.notifier).set('notificationsEnabled', ok);
            if (mounted) setState(() => _notifications = ok);
          }),
          row(LucideIcons.fingerprint, 'Biometria', 'Blocca FARO con Face ID / impronta', _biometrics, () async {
            final bio = ref.read(biometricServiceProvider);
            final ok = await bio.isAvailable() && await bio.authenticate('Attiva il blocco biometrico di FARO');
            if (ok) await ref.read(biometricLockProvider.notifier).set(true);
            if (mounted) setState(() => _biometrics = ok);
          }),
        ],
      ),
    );
  }
}
