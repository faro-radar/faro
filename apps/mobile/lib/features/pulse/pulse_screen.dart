import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/providers.dart';
import '../../design_system/components.dart';
import '../../design_system/tokens.dart';
import '../../design_system/typography.dart';
import '../../motion/interactive_charts.dart';
import '../../motion/motion_scope.dart';
import '../../motion/rolling_number.dart';
import '../../rust_bridge/api/types.dart';
import '../radar/radar_card.dart';
import '../shared/item_actions.dart';

/// Tab 3 — Pulse: cost analysis, "Mesi Pesanti" with haptic scrub, category
/// donut, Promo Cliff watchlist and savings ledger.
class PulseScreen extends ConsumerStatefulWidget {
  const PulseScreen({super.key});

  @override
  ConsumerState<PulseScreen> createState() => _PulseScreenState();
}

class _PulseScreenState extends ConsumerState<PulseScreen> {
  int _month = 0;
  int? _slice;
  bool _monthInitialized = false;

  @override
  Widget build(BuildContext context) {
    final pulse = ref.watch(pulseProvider);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: pulse.when(
          loading: () => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
          error: (e, _) => EmptyState(icon: LucideIcons.triangleAlert, title: 'Spese non disponibili', message: describeError(e)),
          data: _content,
        ),
      ),
    );
  }

  Widget _content(PulseSnapshot pulse) {
    final palette = FaroPalette.of(context);
    if (!_monthInitialized && pulse.months.isNotEmpty) {
      // Start on the heaviest month: the most useful insight first.
      var heaviest = 0;
      for (var i = 1; i < pulse.months.length; i++) {
        if (pulse.months[i].totalCents > pulse.months[heaviest].totalCents) heaviest = i;
      }
      _month = heaviest;
      _monthInitialized = true;
    }
    final month = pulse.months.isEmpty ? null : pulse.months[_month.clamp(0, pulse.months.length - 1)];
    final slices = [
      for (final c in pulse.categories) DonutSlice(label: c.label, value: c.totalCents.toDouble(), color: colorFromHex(c.accentHex)),
    ];
    final selectedSlice = _slice == null || _slice! >= pulse.categories.length ? null : pulse.categories[_slice!];
    return ListView(
      padding: const EdgeInsets.fromLTRB(FaroSpace.x4, FaroSpace.x4, FaroSpace.x4, 140),
      children: [
        Semantics(header: true, child: Text('Spese', style: Theme.of(context).textTheme.displayMedium)),
        const SizedBox(height: FaroSpace.x1),
        Text('I prossimi 12 mesi, in base alle date reali di pagamento.', style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: FaroSpace.x5),
        Row(
          children: [
            Expanded(child: _Kpi(label: 'Costo mensile', cents: pulse.monthlyCostCents, color: palette.beacon)),
            const SizedBox(width: FaroSpace.x3),
            Expanded(child: _Kpi(label: 'Totale 12 mesi', cents: pulse.twelveMonthTotalCents, color: palette.textPrimary)),
          ],
        ),
        const SizedBox(height: FaroSpace.x3),
        _Kpi(label: 'Risparmiati con FARO quest\'anno', cents: pulse.savedThisYearCents, color: palette.statusCalm, wide: true),
        const SectionHeader(label: 'Mesi Pesanti'),
        FaroSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (month != null)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(month.label.toUpperCase(), style: FaroType.overline(palette.textSecondary)),
                          const SizedBox(height: 4),
                          RollingNumber(
                            text: FaroFormat.money(month.totalCents),
                            style: FaroType.number(size: 28, weight: FontWeight.w700, color: month.isHeavy ? palette.statusActionWindow : palette.textPrimary),
                          ),
                        ],
                      ),
                    ),
                    if (month.isHeavy)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: palette.statusActionWindow.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(FaroRadius.pill),
                        ),
                        child: Text('Mese pesante', style: TextStyle(color: palette.ink(palette.statusActionWindow), fontWeight: FontWeight.w700, fontSize: 12)),
                      ),
                  ],
                ),
              const SizedBox(height: FaroSpace.x4),
              InteractiveHeavyMonthsChart(
                totals: pulse.monthTotals.toList(),
                labels: [for (final m in pulse.months) m.label],
                heavy: [for (final m in pulse.months) m.isHeavy],
                threshold: pulse.peakThresholdCents / 100,
                selected: _month,
                onSelected: (i) => setState(() => _month = i),
              ),
              const SizedBox(height: FaroSpace.x2),
              Text(
                'Soglia mese pesante: ${FaroFormat.moneyShort(pulse.peakThresholdCents)} · trascina per esplorare',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (month != null && month.payments.isNotEmpty) ...[
                const Divider(height: FaroSpace.x8),
                for (final p in month.payments)
                  Padding(
                    padding: const EdgeInsets.only(bottom: FaroSpace.x2),
                    child: Row(
                      children: [
                        Text(p.dateLabel.split(' ').first.padLeft(2), style: FaroType.number(size: 13, color: palette.textSecondary)),
                        const SizedBox(width: FaroSpace.x3),
                        Expanded(child: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall)),
                        if (p.isPostPromo) Padding(padding: const EdgeInsets.only(right: 6), child: Icon(LucideIcons.trendingUp, size: 14, color: palette.statusActionWindow)),
                        Text(FaroFormat.money(p.amountCents), style: FaroType.number(size: 13, color: palette.textPrimary)),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
        const SectionHeader(label: 'Per categoria'),
        FaroSurface(
          child: Row(
            children: [
              InteractiveCategoryDonut(
                slices: slices,
                selected: _slice,
                size: 132,
                onSelected: (i) => setState(() => _slice = i),
                center: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(selectedSlice == null ? '12 MESI' : '${(selectedSlice.ratio * 100).round()}%', style: FaroType.overline(palette.textSecondary)),
                    Text(
                      FaroFormat.moneyShort(selectedSlice?.totalCents ?? pulse.twelveMonthTotalCents),
                      style: FaroType.number(size: 14, weight: FontWeight.w700, color: palette.textPrimary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: FaroSpace.x4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < pulse.categories.length; i++)
                      Semantics(
                        button: true,
                        selected: _slice == i,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            Haptics.selection(context);
                            setState(() => _slice = _slice == i ? null : i);
                          },
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: kFaroMinTouchTarget),
                            child: Row(
                            children: [
                              Container(width: 8, height: 8, decoration: BoxDecoration(color: colorFromHex(pulse.categories[i].accentHex), shape: BoxShape.circle)),
                              const SizedBox(width: FaroSpace.x2),
                              Expanded(
                                child: Text(
                                  pulse.categories[i].label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12.5, fontWeight: _slice == i ? FontWeight.w800 : FontWeight.w600, color: palette.textPrimary),
                                ),
                              ),
                              Text('${(pulse.categories[i].ratio * 100).round()}%', style: FaroType.number(size: 12, color: palette.textSecondary)),
                            ],
                          ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (pulse.promoWatchlist.isNotEmpty) ...[
          SectionHeader(
            label: 'Prezzi in aumento',
            trailing: Text(
              pulse.promoExposureCents > 0 ? '${FaroFormat.moneyShort(pulse.promoExposureCents)} a rischio' : '',
              style: FaroType.number(size: 12, color: palette.ink(palette.statusActionWindow)),
            ),
          ),
          for (final card in pulse.promoWatchlist)
            Padding(
              padding: const EdgeInsets.only(bottom: FaroSpace.x3),
              child: RadarCard(card: card, compact: true, onTap: () => context.push('/item/${card.id}')),
            ),
        ],
        if (pulse.savings.isNotEmpty) ...[
          SectionHeader(
            label: 'Registro risparmi',
            trailing: Text(FaroFormat.moneyShort(pulse.savedAllTimeCents), style: FaroType.number(size: 12, color: palette.ink(palette.statusCalm))),
          ),
          for (final s in pulse.savings)
            Padding(
              padding: const EdgeInsets.only(bottom: FaroSpace.x2),
              child: FaroSurface(
                padding: const EdgeInsets.all(FaroSpace.x3),
                child: Row(
                  children: [
                    Icon(LucideIcons.piggyBank, size: 18, color: palette.statusCalm),
                    const SizedBox(width: FaroSpace.x3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
                          Text('${s.reasonLabel} · ${FaroFormat.shortDate(s.recordedAt)}', style: Theme.of(context).textTheme.bodySmall),
                        ],
                      ),
                    ),
                    Text(FaroFormat.money(s.amountCents), style: FaroType.number(size: 13, color: palette.ink(palette.statusCalm))),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({required this.label, required this.cents, required this.color, this.wide = false});

  final String label;
  final int cents;
  final Color color;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return FaroSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(label.toUpperCase(), maxLines: 1, style: FaroType.overline(palette.textSecondary))),
          const SizedBox(height: FaroSpace.x2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: RollingNumber(
              text: FaroFormat.money(cents),
              style: FaroType.number(size: wide ? 26 : 21, weight: FontWeight.w700, color: palette.ink(color)),
            ),
          ),
        ],
      ),
    );
  }
}
