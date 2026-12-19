import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../design_system/components.dart';
import '../../design_system/theme.dart';
import '../../design_system/tokens.dart';
import '../../design_system/typography.dart';
import '../../motion/dual_zone_bar.dart';
import '../../motion/tactile_pressable.dart';
import '../../rust_bridge/api/types.dart';

/// A deadline card on the Radar: status, Dual-Zone bar, countdown, money.
class RadarCard extends StatelessWidget {
  const RadarCard({super.key, required this.card, required this.onTap, this.compact = false});

  final ItemCard card;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final text = Theme.of(context).textTheme;
    final status = palette.statusColor(card.status);
    final accent = colorFromHex(card.categoryAccentHex);
    final days = card.daysUntilFocus;
    final promoJump = card.isPromoCliff && card.postPromoAmountCents != null && card.amountCents != null
        ? card.postPromoAmountCents! - card.amountCents!
        : null;

    return TactilePressable(
      onTap: onTap,
      semanticLabel: '${card.title}. ${card.statusLabel}. ${card.headline}',
      child: Hero(
        tag: 'item-card-${card.id}',
        flightShuttleBuilder: (context, animation, direction, from, to) => Material(
          type: MaterialType.transparency,
          child: to.widget,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Container(
            padding: const EdgeInsets.all(FaroRadius.cardPadding),
            decoration: BoxDecoration(
              color: palette.bgElevated1,
              borderRadius: BorderRadius.circular(FaroRadius.card),
              border: Border.all(color: palette.borderHairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(FaroRadius.inner),
                      ),
                      child: Icon(FaroIcons.category(card.category), size: 20, color: accent),
                    ),
                    const SizedBox(width: FaroSpace.x3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(card.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleMedium),
                          const SizedBox(height: 2),
                          Text(
                            [card.provider, card.spaceName].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: FaroSpace.x2),
                    _Countdown(days: days, color: status),
                  ],
                ),
                const SizedBox(height: FaroSpace.x3),
                Row(
                  children: [
                    StatusPill(status: card.status, label: card.statusLabel),
                    const SizedBox(width: FaroSpace.x2),
                    if (card.isSnoozed)
                      Padding(
                        padding: const EdgeInsets.only(right: FaroSpace.x2),
                        child: Icon(LucideIcons.alarmClock, size: 14, color: palette.textSecondary),
                      ),
                    Expanded(
                      child: Text(
                        FaroFormat.keepAmounts(card.headline),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(color: palette.ink(status), fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
                if (!compact) ...[
                  const SizedBox(height: FaroSpace.x3),
                  DualZoneProgressBar(
                    progress: card.progressRatio,
                    actionZoneStart: card.actionZoneStartRatio,
                    statusColor: status,
                    height: 8,
                  ),
                ],
                if (card.amountLabel != null || promoJump != null) ...[
                  const SizedBox(height: FaroSpace.x3),
                  Row(
                    children: [
                      Expanded(
                        child: card.amountLabel == null
                            ? const SizedBox.shrink()
                            : Text(
                                card.recurrence == RecurrenceDto.none
                                    ? card.amountLabel!
                                    : '${card.amountLabel} · ${card.recurrenceLabel.toLowerCase()}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: FaroType.number(size: 13, color: palette.textSecondary, weight: FontWeight.w500),
                              ),
                      ),
                      const SizedBox(width: FaroSpace.x2),
                      if (promoJump != null && promoJump > 0)
                        _Badge(
                          icon: LucideIcons.trendingUp,
                          label: 'Aumento ${FaroFormat.signedMoney(promoJump)}',
                          color: palette.statusActionWindow,
                        )
                      else if (card.returnDaysLeft != null)
                        _Badge(
                          icon: LucideIcons.undo2,
                          label: 'Reso: ${card.returnDaysLeft} gg',
                          color: palette.statusCalm,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Countdown extends StatelessWidget {
  const _Countdown({required this.days, required this.color});

  final int days;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final expired = days < 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          days.abs().toString(),
          style: FaroType.number(size: 22, weight: FontWeight.w700, color: palette.ink(color), letterSpacing: -0.6),
        ),
        Text(
          expired ? 'gg fa' : (days == 1 ? 'giorno' : 'giorni'),
          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: palette.textSecondary),
        ),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.label, required this.color});

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(FaroRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: FaroPalette.of(context).ink(color))),
        ],
      ),
    );
  }
}

/// iOS-style row of the Radar, inside an [InsetGroup]: category tile, title,
/// one line in the status colour, and the days left. Act-now rows also show
/// a slim Dual-Zone bar.
class RadarRow extends StatelessWidget {
  const RadarRow({super.key, required this.card, required this.onTap, this.showBar = false});

  final ItemCard card;
  final VoidCallback onTap;
  final bool showBar;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final text = Theme.of(context).textTheme;
    final status = palette.statusColor(card.status);
    final accent = colorFromHex(card.categoryAccentHex);
    final days = card.daysUntilFocus;
    return TactilePressable(
      onTap: onTap,
      semanticLabel: '${card.title}. ${card.statusLabel}. ${card.headline}',
      child: Hero(
        tag: 'item-card-${card.id}',
        flightShuttleBuilder: (context, animation, direction, from, to) => Material(type: MaterialType.transparency, child: to.widget),
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(FaroSpace.x4, FaroSpace.x3, FaroSpace.x3, FaroSpace.x3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    // Filled squircle with a white glyph, as iOS settings rows.
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(9),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color.lerp(accent, Colors.white, 0.18)!, Color.lerp(accent, Colors.black, 0.12)!],
                        ),
                      ),
                      child: Icon(FaroIcons.category(card.category), size: 17, color: Colors.white),
                    ),
                    const SizedBox(width: FaroSpace.x3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(card.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleMedium),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              if (card.isSnoozed) ...[
                                Icon(LucideIcons.alarmClock, size: 13, color: palette.textSecondary),
                                const SizedBox(width: 4),
                              ],
                              Expanded(
                                child: Text(
                                  FaroFormat.keepAmounts(card.headline),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: text.bodySmall?.copyWith(color: palette.ink(status), fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: FaroSpace.x2),
                    _Countdown(days: days, color: status),
                    const SizedBox(width: FaroSpace.x1),
                    Icon(LucideIcons.chevronRight, size: 18, color: palette.textMuted),
                  ],
                ),
                if (showBar) ...[
                  const SizedBox(height: FaroSpace.x3),
                  Padding(
                    padding: const EdgeInsets.only(left: 44, right: 22),
                    child: DualZoneProgressBar(
                      progress: card.progressRatio,
                      actionZoneStart: card.actionZoneStartRatio,
                      statusColor: status,
                      height: 6,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
