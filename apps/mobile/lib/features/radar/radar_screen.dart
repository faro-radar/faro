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

/// Scroll distance over which the large title gives way to the compact bar.
const double kRadarCollapseDistance = 64;

/// Tab 1 — Radar: the next deadline first, then everything else by period.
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
      _collapse.value = ((_scroll.offset - 24) / kRadarCollapseDistance).clamp(0.0, 1.0);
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
                SliverToBoxAdapter(child: SizedBox(height: topInset + FaroSpace.x2)),
                SliverToBoxAdapter(child: _LargeTitle(snapshot: snapshot)),
                SliverToBoxAdapter(child: SpringEntrance(index: 0, child: NextUpCard(snapshot: snapshot))),
                SliverToBoxAdapter(child: SpringEntrance(index: 1, child: _Counters(snapshot: snapshot))),
                SliverToBoxAdapter(child: _SpacePills(spaces: snapshot.spaces)),
                SliverToBoxAdapter(child: _PulseStrip(snapshot: snapshot)),
                ..._sections(context, snapshot),
                const SliverToBoxAdapter(child: SizedBox(height: 140)),
              ],
            ),
            Positioned(top: 0, left: 0, right: 0, child: _CompactBar(snapshot: snapshot, collapse: _collapse)),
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
        _sliverHeader('Da fare ora', trailing: '${actNow.length}'),
        _group(actNow, showBar: true),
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
          _group(groups[bucket]!),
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

  /// One iOS-style inset group per section; rows rise in on a spring, one
  /// after the other, and still swipe to renew or snooze.
  Widget _group(List<ItemCard> cards, {bool showBar = false}) => SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: FaroSpace.x4),
        sliver: SliverToBoxAdapter(
          child: InsetGroup(
            children: [
              for (final (index, card) in cards.indexed)
                SpringEntrance(
                  key: ValueKey('row-${card.id}'),
                  index: index,
                  child: SwipeableRadarCard(
                    key: ValueKey('swipe-${card.id}'),
                    borderRadius: 0,
                    rightLabel: card.recurrence == RecurrenceDto.none ? 'Completa' : 'Rinnova',
                    onCommitRight: () => commitItem(context, ref, card),
                    onSnooze: (days) => snoozeItem(context, ref, card, days),
                    child: RadarRow(card: card, showBar: showBar, onTap: () => context.push('/item/${card.id}')),
                  ),
                ),
            ],
          ),
        ),
      );
}

/// iOS large title: the date above, "Radar", the summary below and the
/// range on the right.
class _LargeTitle extends StatelessWidget {
  const _LargeTitle({required this.snapshot});

  final HorizonSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(FaroSpace.x5, 0, FaroSpace.x4, FaroSpace.x3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(FaroFormat.longDate(snapshot.today).toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: FaroType.overline(palette.textSecondary)),
                const SizedBox(height: 2),
                Semantics(header: true, child: Text('Radar', style: Theme.of(context).textTheme.displayMedium)),
                Text(snapshot.headline, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: palette.ink(palette.statusColor(snapshot.tone)), fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          const SizedBox(width: FaroSpace.x2),
          const _RangeSelector(),
        ],
      ),
    );
  }
}

/// The most pressing deadline, as a large glass card (an iOS widget): what it
/// is, how many days are left, what to do, and one button to do it. The
/// Living Horizon shader glows as a strip along its bottom edge.
class NextUpCard extends StatelessWidget {
  const NextUpCard({super.key, required this.snapshot});

  final HorizonSnapshot snapshot;

  static final ValueNotifier<double> _horizonShape = ValueNotifier(0.35);

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final text = Theme.of(context).textTheme;
    final card = snapshot.actNow.firstOrNull ?? snapshot.upcoming.firstOrNull;
    final status = card == null ? HorizonStatusDto.calm : card.status;
    final tone = palette.statusColor(status);
    void open() {
      if (card != null) context.push('/item/${card.id}');
    }

    final content = card == null
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(LucideIcons.sunrise, size: 28, color: palette.ink(palette.statusCalm)),
              const SizedBox(height: FaroSpace.x3),
              Text('Tutto tranquillo', style: text.headlineSmall),
              const SizedBox(height: FaroSpace.x1),
              Text('Nessuna scadenza in questo intervallo. Tocca + per aggiungerne una.', style: text.bodyMedium),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  StatusPill(status: card.status, label: card.statusLabel),
                  const Spacer(),
                  Text('PROSSIMA SCADENZA', style: FaroType.overline(palette.textSecondary)),
                ],
              ),
              const SizedBox(height: FaroSpace.x3),
              Text(card.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: text.headlineSmall),
              if ((card.provider ?? '').isNotEmpty) Text(card.provider!, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodySmall),
              const SizedBox(height: FaroSpace.x2),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  RollingNumber(
                    text: card.daysUntilFocus.abs().toString(),
                    style: FaroType.number(size: 52, weight: FontWeight.w700, color: palette.ink(tone), letterSpacing: -2),
                  ),
                  const SizedBox(width: FaroSpace.x2),
                  Text(
                    card.daysUntilFocus < 0 ? 'giorni fa' : (card.daysUntilFocus == 1 ? 'giorno' : 'giorni'),
                    style: text.titleMedium?.copyWith(color: palette.textSecondary),
                  ),
                ],
              ),
              Text(FaroFormat.keepAmounts(card.headline), maxLines: 2, overflow: TextOverflow.ellipsis, style: text.bodyMedium?.copyWith(color: palette.ink(tone), fontWeight: FontWeight.w600)),
              const SizedBox(height: FaroSpace.x4),
              FaroButton(label: 'Vedi cosa fare', icon: LucideIcons.arrowRight, onPressed: open),
            ],
          );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: FaroSpace.x4),
      child: Semantics(
        container: true,
        label: card == null ? null : 'Prossima scadenza',
        child: TactilePressable(
          onTap: card == null ? null : open,
          semanticLabel: card == null ? 'Tutto tranquillo' : '${card.title}. ${card.statusLabel}. ${card.headline}',
          child: GlassPanel(
            borderRadius: 28,
            child: Stack(
              children: [
                // The horizon as a glowing strip under the content, never under text.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 72,
                  child: ExcludeSemantics(
                    child: HorizonRadarCanvas(collapse: _horizonShape, nodes: const [], tone: status),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(FaroSpace.x5, FaroSpace.x5, FaroSpace.x5, 72),
                  child: content,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Three plain counts under the card.
class _Counters extends StatelessWidget {
  const _Counters({required this.snapshot});

  final HorizonSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    Widget counter(int value, String label, Color color) => Expanded(
          child: GlassPanel(
            borderRadius: 18,
            padding: const EdgeInsets.symmetric(horizontal: FaroSpace.x3, vertical: FaroSpace.x3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RollingNumber(text: '$value', style: FaroType.number(size: 22, weight: FontWeight.w700, color: palette.ink(color))),
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(label, maxLines: 1, style: Theme.of(context).textTheme.labelMedium)),
              ],
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(FaroSpace.x4, FaroSpace.x3, FaroSpace.x4, FaroSpace.x2),
      child: Row(
        children: [
          counter(snapshot.urgentCount + snapshot.actionWindowCount, 'da fare', palette.statusActionWindow),
          const SizedBox(width: FaroSpace.x2),
          counter(snapshot.approachingCount, 'in arrivo', palette.statusApproaching),
          const SizedBox(width: FaroSpace.x2),
          counter(snapshot.calmCount, 'tranquille', palette.statusCalm),
        ],
      ),
    );
  }
}

/// iOS inline title: a glass bar that fades in once the large title has
/// scrolled away.
class _CompactBar extends StatelessWidget {
  const _CompactBar({required this.snapshot, required this.collapse});

  final HorizonSnapshot snapshot;
  final ValueListenable<double> collapse;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    return ValueListenableBuilder<double>(
      valueListenable: collapse,
      builder: (context, c, child) => c <= 0.01
          ? const SizedBox.shrink()
          : IgnorePointer(ignoring: c < 0.5, child: Opacity(opacity: c, child: child)),
      child: ClipRect(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            height: topInset + 48,
            padding: EdgeInsets.only(top: topInset),
            decoration: BoxDecoration(
              color: palette.bgGlass,
              border: Border(bottom: BorderSide(color: palette.borderHairline)),
            ),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(width: 8, height: 8, decoration: BoxDecoration(color: palette.statusColor(snapshot.tone), shape: BoxShape.circle)),
                const SizedBox(width: FaroSpace.x2),
                Text('Radar', style: Theme.of(context).textTheme.titleMedium),
                Flexible(
                  child: Text(' · ${snapshot.headline}', maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                ),
              ],
            ),
          ),
        ),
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
                              color: days == selected ? palette.beacon : Colors.transparent,
                              borderRadius: BorderRadius.circular(FaroRadius.pill),
                            ),
                            child: Text(
                              label(days),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: days == selected ? palette.onBeacon : palette.textSecondary,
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
                    border: Border.all(color: palette.beacon.withValues(alpha: 0.55)),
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
                      FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(label, maxLines: 1, style: FaroType.overline(palette.textSecondary).copyWith(letterSpacing: 0.2))),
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
          chip('Al mese', snapshot.monthlyEquivalentCents, palette.beacon, LucideIcons.activity),
          const SizedBox(width: FaroSpace.x3),
          chip('Risparmiati ${snapshot.today.substring(0, 4)}', snapshot.savedThisYearCents, palette.statusCalm, LucideIcons.piggyBank),
        ],
      ),
    );
  }
}
