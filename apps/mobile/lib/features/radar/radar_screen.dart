import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/providers.dart';
import '../../design_system/components.dart';
import '../../design_system/theme.dart';
import '../../design_system/tokens.dart';
import '../../design_system/typography.dart';
import '../../motion/horizon_radar.dart';
import '../../motion/motion_scope.dart';
import '../../motion/motion_tokens.dart';
import '../../motion/rolling_number.dart';
import '../../motion/swipeable_radar_card.dart';
import '../../motion/tactile_pressable.dart';
import '../../rust_bridge/api/types.dart';
import '../shared/item_actions.dart';
import 'radar_card.dart';

const double kRadarHeaderExpanded = 300;
const double kRadarHeaderCollapsed = 132;
const double kRadarCollapseDistance = 140;

/// Tab 1 — Radar: the Living Horizon.
class RadarScreen extends ConsumerStatefulWidget {
  const RadarScreen({super.key});

  @override
  ConsumerState<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends ConsumerState<RadarScreen> {
  final ScrollController _scroll = ScrollController();

  /// Scroll → collapse (0..1). Updated by a listener, never by setState.
  final ValueNotifier<double> _collapse = ValueNotifier(0);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      _collapse.value = (_scroll.offset / kRadarCollapseDistance).clamp(0.0, 1.0);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _collapse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final horizon = ref.watch(horizonProvider);
    final topInset = MediaQuery.paddingOf(context).top;
    return Scaffold(
      body: horizon.when(
        loading: () => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        error: (e, _) => EmptyState(
          icon: LucideIcons.triangleAlert,
          title: 'Motore non disponibile',
          message: describeError(e),
        ),
        data: (snapshot) => Stack(
          children: [
            CustomScrollView(
              controller: _scroll,
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              slivers: [
                SliverToBoxAdapter(child: SizedBox(height: kRadarHeaderExpanded + topInset)),
                SliverToBoxAdapter(child: _SpacePills(spaces: snapshot.spaces)),
                SliverToBoxAdapter(child: _PulseStrip(snapshot: snapshot)),
                ..._sections(context, snapshot),
                const SliverToBoxAdapter(child: SizedBox(height: 140)),
              ],
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: ValueListenableBuilder<double>(
                valueListenable: _collapse,
                builder: (context, c, child) => SizedBox(
                  height: ui.lerpDouble(kRadarHeaderExpanded, kRadarHeaderCollapsed, c)! + topInset,
                  child: child,
                ),
                child: _RadarHeader(snapshot: snapshot, collapse: _collapse),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _sections(BuildContext context, HorizonSnapshot snapshot) {
    final filter = ref.watch(spaceFilterProvider);
    bool keep(ItemCard c) => filter == null || c.spaceId == filter;
    final actNow = snapshot.actNow.where(keep).toList();
    final upcoming = snapshot.upcoming.where(keep).toList();
    final groups = <BucketDto, List<ItemCard>>{};
    for (final card in upcoming) {
      groups.putIfAbsent(card.bucket, () => []).add(card);
    }
    const order = [BucketDto.thisWeek, BucketDto.thisMonth, BucketDto.nextThreeMonths, BucketDto.later];
    const labels = {
      BucketDto.thisWeek: 'Questa settimana',
      BucketDto.thisMonth: 'Questo mese',
      BucketDto.nextThreeMonths: 'Prossimi 3 mesi',
      BucketDto.later: 'Più avanti',
    };
    return [
      if (actNow.isNotEmpty) ...[
        _sliverHeader('Finestra Aperta — Agisci Ora', trailing: '${actNow.length}'),
        _cardList(actNow, swipeable: true),
      ],
      if (actNow.isEmpty && upcoming.isEmpty)
        const SliverToBoxAdapter(
          child: EmptyState(
            icon: LucideIcons.sunrise,
            title: 'Orizzonte sereno',
            message: 'Nessuna scadenza in questo intervallo. Tocca + per aggiungerne una in pochi secondi.',
          ),
        ),
      for (final bucket in order)
        if (groups[bucket]?.isNotEmpty ?? false) ...[
          _sliverHeader(labels[bucket]!, trailing: '${groups[bucket]!.length}'),
          _cardList(groups[bucket]!, swipeable: true),
        ],
    ];
  }

  Widget _sliverHeader(String label, {String? trailing}) => SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: FaroSpace.x4),
        sliver: SliverToBoxAdapter(
          child: SectionHeader(
            label: label,
            trailing: trailing == null
                ? null
                : Text(trailing, style: FaroType.number(size: 12, color: FaroPalette.of(context).textSecondary)),
          ),
        ),
      );

  Widget _cardList(List<ItemCard> cards, {required bool swipeable}) => SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: FaroSpace.x4),
        sliver: SliverList.separated(
          itemCount: cards.length,
          separatorBuilder: (_, _) => const SizedBox(height: FaroSpace.x3),
          itemBuilder: (context, index) {
            final card = cards[index];
            final tile = RadarCard(card: card, onTap: () => context.push('/item/${card.id}'));
            if (!swipeable) return tile;
            return SwipeableRadarCard(
              key: ValueKey('swipe-${card.id}'),
              rightLabel: card.recurrence == RecurrenceDto.none ? 'Completa' : 'Rinnova',
              onCommitRight: () => commitItem(context, ref, card),
              onSnooze: (days) => snoozeItem(context, ref, card, days),
              child: tile,
            );
          },
        ),
      );
}

class _RadarHeader extends ConsumerWidget {
  const _RadarHeader({required this.snapshot, required this.collapse});

  final HorizonSnapshot snapshot;
  final ValueListenable<double> collapse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = FaroPalette.of(context);
    final nodes = RadarNode.unpack(snapshot.radarNodes, snapshot.radarItemIds.inner);
    final topInset = MediaQuery.paddingOf(context).top;
    final tone = palette.statusColor(snapshot.tone);
    String counted(int n, String one, String many) => '$n ${n == 1 ? one : many}';
    final subtitle = [
      if (snapshot.urgentCount > 0) counted(snapshot.urgentCount, 'urgente', 'urgenti'),
      if (snapshot.actionWindowCount > 0) counted(snapshot.actionWindowCount, 'finestra aperta', 'finestre aperte'),
      if (snapshot.approachingCount > 0) '${snapshot.approachingCount} in arrivo',
      if (snapshot.calmCount > 0) counted(snapshot.calmCount, 'serena', 'serene'),
    ].join(' · ');
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          HorizonRadarCanvas(
            collapse: collapse,
            nodes: nodes,
            tone: snapshot.tone,
            semanticsLabel: 'Radar orizzonte: ${snapshot.headline}',
            onNodeTap: (id) => context.push('/item/$id'),
          ),
          // Bottom hairline when collapsed (glass edge).
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: ValueListenableBuilder<double>(
              valueListenable: collapse,
              builder: (context, c, _) => Container(height: 1, color: palette.borderHairline.withValues(alpha: palette.borderHairline.a * c)),
            ),
          ),
          Positioned(
            top: topInset + FaroSpace.x1,
            left: FaroSpace.x5,
            right: FaroSpace.x4,
            child: Row(
              children: [
                Text('FARO', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 5, fontSize: 13, color: palette.ink(palette.beaconGold))),
                const SizedBox(width: FaroSpace.x3),
                Expanded(
                  child: Text(
                    FaroFormat.longDate(snapshot.today),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ),
                const SizedBox(width: FaroSpace.x2),
                const _RangeSelector(),
              ],
            ),
          ),
          Positioned(
            left: FaroSpace.x5,
            right: FaroSpace.x5,
            top: topInset + 52,
            child: ValueListenableBuilder<double>(
              valueListenable: collapse,
              builder: (context, c, child) => Opacity(
                opacity: (1 - c * 1.6).clamp(0.0, 1.0),
                child: Transform.translate(offset: Offset(0, -c * 24), child: child),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(snapshot.headline, style: Theme.of(context).textTheme.displayMedium?.copyWith(color: palette.textPrimary)),
                  ),
                  const SizedBox(height: FaroSpace.x1),
                  Text(subtitle, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: palette.ink(tone))),
                ],
              ),
            ),
          ),
          Positioned(
            left: FaroSpace.x5,
            top: topInset + 52,
            child: ValueListenableBuilder<double>(
              valueListenable: collapse,
              builder: (context, c, _) => Opacity(
                opacity: ((c - 0.55) / 0.45).clamp(0.0, 1.0),
                child: Row(
                  children: [
                    Container(width: 8, height: 8, decoration: BoxDecoration(color: tone, shape: BoxShape.circle)),
                    const SizedBox(width: FaroSpace.x2),
                    Text(snapshot.headline, style: Theme.of(context).textTheme.titleMedium),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RangeSelector extends ConsumerWidget {
  const _RangeSelector();

  static String label(int days) => switch (days) {
        30 => '30g',
        90 => '90g',
        _ => '1 Anno',
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = FaroPalette.of(context);
    final selected = ref.watch(horizonRangeProvider);
    void select(int days) {
      Haptics.selection(context);
      ref.read(horizonRangeProvider.notifier).select(days);
    }

    // The glass pill is 38 px tall; each option keeps a full 44 px hit area.
    return SizedBox(
      height: kFaroMinTouchTarget,
      child: Stack(
        children: [
          const Positioned.fill(
            top: 3,
            bottom: 3,
            child: GlassPanel(borderRadius: FaroRadius.pill, blur: 14, child: SizedBox.expand()),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final days in HorizonRange.options)
                  Semantics(
                    selected: days == selected,
                    button: true,
                    label: 'Orizzonte ${label(days)}',
                    excludeSemantics: true,
                    onTap: () => select(days),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => select(days),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: kFaroMinTouchTarget),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: AnimatedContainer(
                            duration: FaroMotion.fast,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: days == selected ? palette.beaconGold : Colors.transparent,
                              borderRadius: BorderRadius.circular(FaroRadius.pill),
                            ),
                            child: Text(
                              label(days),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: days == selected ? kInkOnGold : palette.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Space filter pills with a physical sliding indicator.
class _SpacePills extends ConsumerStatefulWidget {
  const _SpacePills({required this.spaces});

  final List<SpaceDto> spaces;

  @override
  ConsumerState<_SpacePills> createState() => _SpacePillsState();
}

class _SpacePillsState extends ConsumerState<_SpacePills> {
  final GlobalKey _stackKey = GlobalKey();
  final Map<int?, GlobalKey> _keys = {};
  Rect? _indicator;

  void _measure() {
    final selected = ref.read(spaceFilterProvider);
    final pill = _keys[selected]?.currentContext?.findRenderObject() as RenderBox?;
    final stack = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (pill == null || stack == null || !pill.attached) return;
    final offset = pill.localToGlobal(Offset.zero, ancestor: stack);
    final rect = offset & pill.size;
    if (rect != _indicator) setState(() => _indicator = rect);
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final selected = ref.watch(spaceFilterProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _measure();
    });
    final entries = <(int?, String)>[(null, 'Tutti'), for (final s in widget.spaces) (s.id, s.name)];
    final reduce = MotionScope.reduceMotion(context);
    return SizedBox(
      height: 48,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: FaroSpace.x4),
        child: Stack(
          key: _stackKey,
          children: [
            if (_indicator != null)
              AnimatedPositioned(
                duration: reduce ? Duration.zero : const Duration(milliseconds: 380),
                curve: Curves.easeOutBack,
                left: _indicator!.left,
                top: _indicator!.top,
                width: _indicator!.width,
                height: _indicator!.height,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: palette.bgElevated2,
                    borderRadius: BorderRadius.circular(FaroRadius.pill),
                    border: Border.all(color: palette.beaconGold.withValues(alpha: 0.55)),
                  ),
                ),
              ),
            Row(
              children: [
                for (final (id, name) in entries)
                  Padding(
                    padding: const EdgeInsets.only(right: FaroSpace.x2),
                    child: TactilePressable(
                      key: _keys.putIfAbsent(id, GlobalKey.new),
                      semanticLabel: 'Filtra spazio $name',
                      onTap: () => ref.read(spaceFilterProvider.notifier).select(id),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        alignment: Alignment.center,
                        child: Text(
                          name,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: id == selected ? palette.textPrimary : palette.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Pulse & Savings strip: monthly equivalent cost + saved this year.
class _PulseStrip extends StatelessWidget {
  const _PulseStrip({required this.snapshot});

  final HorizonSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    Widget chip(String label, int cents, Color color, IconData icon) => Expanded(
          child: FaroSurface(
            padding: const EdgeInsets.symmetric(horizontal: FaroSpace.x4, vertical: FaroSpace.x3),
            child: Row(
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: FaroSpace.x3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: FaroType.overline(palette.textSecondary).copyWith(letterSpacing: 0.2)),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: RollingNumber(
                          text: FaroFormat.money(cents),
                          style: FaroType.number(size: 17, weight: FontWeight.w700, color: palette.textPrimary),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(FaroSpace.x4, FaroSpace.x2, FaroSpace.x4, 0),
      child: Row(
        children: [
          chip('Al mese', snapshot.monthlyEquivalentCents, palette.beaconGold, LucideIcons.activity),
          const SizedBox(width: FaroSpace.x3),
          chip('Risparmiati ${snapshot.today.substring(0, 4)}', snapshot.savedThisYearCents, palette.statusCalm, LucideIcons.piggyBank),
        ],
      ),
    );
  }
}
