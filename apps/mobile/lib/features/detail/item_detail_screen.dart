import 'dart:io';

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
import '../../motion/dual_zone_bar.dart';
import '../../motion/foil_card_surface.dart';
import '../../motion/motion_scope.dart';
import '../../motion/motion_tokens.dart';
import '../../motion/rolling_number.dart';
import '../../motion/savings_ripple_overlay.dart';
import '../../rust_bridge/api/types.dart';
import '../capture/item_form.dart';
import '../shared/item_actions.dart';
import 'action_kit_sheet.dart';
import 'attachment_viewer.dart';

/// Item detail: hero pass, Action Kit, proofs, asset timeline and the fixed
/// "Rinnova & Archivia" / "Completa & Registra Risparmio" bar.
class ItemDetailScreen extends ConsumerStatefulWidget {
  const ItemDetailScreen({super.key, required this.itemId});

  final int itemId;

  @override
  ConsumerState<ItemDetailScreen> createState() => _ItemDetailScreenState();
}

class _ItemDetailScreenState extends ConsumerState<ItemDetailScreen> with SingleTickerProviderStateMixin {
  /// One controller drives the 45 ms staggered reveal of the inner blocks.
  late final AnimationController _reveal = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  final GlobalKey _resolveKey = GlobalKey();
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reveal.value > 0 || _reveal.isAnimating) return;
    if (MotionScope.reduceMotion(context)) {
      _reveal.value = 1;
    } else {
      _reveal.forward();
    }
  }

  @override
  void dispose() {
    _reveal.dispose();
    super.dispose();
  }

  Widget _staggered(int index, Widget child) {
    final start = (index * FaroMotion.heroStagger.inMilliseconds) / 700;
    final animation = CurvedAnimation(
      parent: _reveal,
      curve: Interval(start.clamp(0.0, 0.9), (start + 0.45).clamp(0.0, 1.0), curve: Curves.easeOutCubic),
    );
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) => Opacity(
        opacity: animation.value,
        child: Transform.translate(offset: Offset(0, (1 - animation.value) * 16), child: child),
      ),
      child: child,
    );
  }

  Future<void> _renew(ItemDetail detail) async {
    final card = detail.card;
    final suggested = card.isPromoCliff ? card.postPromoAmountCents : card.amountCents;
    final controller = TextEditingController(text: suggested == null ? '' : FaroFormat.money(suggested).replaceFirst('€ ', '').replaceAll('.', ''));
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(FaroSpace.x5, FaroSpace.x5, FaroSpace.x5, MediaQuery.viewInsetsOf(context).bottom + FaroSpace.x5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Rinnova & Archivia', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: FaroSpace.x2),
            Text(
              'Il ciclo attuale finisce nella timeline dell\'asset con il suo importo; la nuova scadenza viene calcolata dalla ricorrenza.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: FaroSpace.x4),
            TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Nuovo importo per periodo (€)'),
            ),
            const SizedBox(height: FaroSpace.x5),
            FaroButton(label: 'Conferma rinnovo', icon: LucideIcons.refreshCw, expand: true, onPressed: () => Navigator.of(context).pop(true)),
          ],
        ),
      ),
    );
    final amount = FaroFormat.parseMoneyInput(controller.text);
    controller.dispose();
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final result = await ref.read(gatewayProvider).renew(widget.itemId, newAmountCents: amount);
      if (!mounted) return;
      Haptics.medium(context);
      final delta = result.deltaCents;
      showFaroSnack(
        context,
        delta == null || delta == 0
            ? 'Ciclo ${result.archivedLabel} archiviato'
            : 'Ciclo archiviato · ${FaroFormat.signedMoney(delta)} rispetto al precedente',
      );
    } on Object catch (e) {
      if (mounted) showFaroSnack(context, describeError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resolve(ItemDetail detail) async {
    final suggestion = detail.savingSuggestion;
    final controller = TextEditingController(
      text: suggestion == null ? '' : FaroFormat.money(suggestion.amountCents).replaceFirst('€ ', '').replaceAll('.', ''),
    );
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(FaroSpace.x5, FaroSpace.x5, FaroSpace.x5, MediaQuery.viewInsetsOf(context).bottom + FaroSpace.x5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Completa & Registra Risparmio', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: FaroSpace.x2),
            Text(
              suggestion?.explanation ?? 'Segna la scadenza come completata. Puoi registrare quanto hai risparmiato agendo in tempo.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: FaroSpace.x4),
            TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: suggestion == null ? 'Risparmio (€, facoltativo)' : 'Risparmio · ${suggestion.reasonLabel} (€)'),
            ),
            const SizedBox(height: FaroSpace.x5),
            FaroButton(label: 'Completa', kind: FaroButtonKind.success, icon: LucideIcons.badgeCheck, expand: true, onPressed: () => Navigator.of(context).pop(true)),
          ],
        ),
      ),
    );
    final saved = FaroFormat.parseMoneyInput(controller.text);
    controller.dispose();
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final result = await ref.read(gatewayProvider).resolve(widget.itemId, savedAmountCents: saved);
      if (!mounted) return;
      final box = _resolveKey.currentContext?.findRenderObject() as RenderBox?;
      final origin = box == null ? MediaQuery.sizeOf(context).center(Offset.zero) : box.localToGlobal(box.size.center(Offset.zero));
      await SavingsRippleOverlay.play(context, origin: origin);
      if (!mounted) return;
      if ((result.savedAmountCents ?? 0) > 0) {
        await showDialog<void>(
          context: context,
          builder: (context) => _SavedDialog(saved: result.savedAmountCents!, yearTotal: result.savedThisYearCents),
        );
      } else {
        showFaroSnack(context, '${detail.card.title} completato');
      }
    } on Object catch (e) {
      if (mounted) showFaroSnack(context, describeError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addProof() async {
    final files = ref.read(fileServiceProvider);
    final picked = await files.pickImage(fromCamera: false);
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final gateway = ref.read(gatewayProvider);
      final dir = await files.vaultDirectory();
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final original = File('${dir.path}${Platform.pathSeparator}${stamp}_${picked.name}');
      await original.writeAsBytes(picked.bytes, flush: true);
      final enhanced = await gateway.enhanceReceipt(picked.bytes);
      final enhancedFile = File('${dir.path}${Platform.pathSeparator}${stamp}_rust.png');
      await enhancedFile.writeAsBytes(enhanced.bytes, flush: true);
      await gateway.addAttachment(
        itemId: widget.itemId,
        kind: AttachmentKindDto.receiptScan,
        localPath: original.path,
        enhancedPath: enhancedFile.path,
        label: 'Prova d\'acquisto',
        fileSizeBytes: picked.bytes.length,
      );
    } on Object catch (e) {
      if (mounted) showFaroSnack(context, describeError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(itemDetailProvider(widget.itemId));
    return Scaffold(
      body: detail.when(
        loading: () => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        error: (e, _) => SafeArea(
          child: EmptyState(icon: LucideIcons.searchX, title: 'Scheda non trovata', message: describeError(e), action: FaroButton(label: 'Indietro', onPressed: () => context.pop())),
        ),
        data: (d) => _body(context, d),
      ),
    );
  }

  Widget _body(BuildContext context, ItemDetail detail) {
    final palette = FaroPalette.of(context);
    final card = detail.card;
    final status = palette.statusColor(card.status);
    final accent = colorFromHex(card.categoryAccentHex);
    final active = card.itemStatus == ItemStatusDto.active;
    final fields = <(String, String)>[
      if (detail.input.customerCode != null) ('Codice cliente', detail.input.customerCode!),
      if (detail.input.serialNumber != null) ('Seriale', detail.input.serialNumber!),
      if (detail.input.policyOrDocNumber != null) ('Polizza / N. doc', detail.input.policyOrDocNumber!),
      if (card.amountLabel != null) ('Importo', card.amountLabel!),
    ];
    return Stack(
      children: [
        CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: true,
              backgroundColor: palette.bgPrimary.withValues(alpha: 0.92),
              leading: IconButton(tooltip: 'Indietro', icon: const Icon(LucideIcons.chevronLeft), onPressed: () => context.pop()),
              title: Text(card.categoryLabel, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: palette.textSecondary)),
              actions: [
                IconButton(
                  tooltip: 'Modifica',
                  icon: const Icon(LucideIcons.pencil, size: 20),
                  onPressed: () => ItemFormSheet.show(context, initial: detail.input, itemId: card.id),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Altre azioni',
                  icon: const Icon(LucideIcons.ellipsis),
                  onSelected: (value) async {
                    final gateway = ref.read(gatewayProvider);
                    if (value == 'delete') {
                      await gateway.deleteItem(card.id);
                      if (context.mounted) context.pop();
                    } else if (value == 'reactivate') {
                      await gateway.reactivate(card.id);
                    }
                  },
                  itemBuilder: (_) => [
                    if (!active) const PopupMenuItem(value: 'reactivate', child: Text('Riattiva')),
                    const PopupMenuItem(value: 'delete', child: Text('Elimina scheda')),
                  ],
                ),
              ],
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(FaroSpace.x4, FaroSpace.x2, FaroSpace.x4, 160),
              sliver: SliverList.list(
                children: [
                  Hero(
                    tag: 'item-card-${card.id}',
                    child: Material(
                      type: MaterialType.transparency,
                      child: FoilCardSurface(
                        accent: accent,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(FaroIcons.category(card.category), color: accent, size: 22),
                                const SizedBox(width: FaroSpace.x2),
                                Expanded(child: Text(card.spaceName, style: Theme.of(context).textTheme.labelMedium)),
                                StatusPill(status: card.status, label: card.statusLabel),
                              ],
                            ),
                            const SizedBox(height: FaroSpace.x4),
                            Text(card.title, style: Theme.of(context).textTheme.headlineMedium),
                            if (card.provider != null) Text(card.provider!, style: Theme.of(context).textTheme.bodyMedium),
                            const SizedBox(height: FaroSpace.x5),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                RollingNumber(
                                  text: card.daysUntilFocus.abs().toString(),
                                  style: FaroType.number(size: 56, weight: FontWeight.w700, color: status, letterSpacing: -2),
                                  semanticsLabel: '${card.daysUntilFocus.abs()} giorni',
                                ),
                                const SizedBox(width: FaroSpace.x2),
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Text(
                                    card.daysUntilFocus < 0
                                        ? 'giorni fa'
                                        : card.focus == FocusKindDto.returnWindow
                                            ? 'giorni per il reso'
                                            : 'giorni alla scadenza',
                                    style: Theme.of(context).textTheme.bodyMedium,
                                  ),
                                ),
                              ],
                            ),
                            Text(card.headline, style: TextStyle(color: status, fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: FaroSpace.x4),
                  _staggered(
                    0,
                    FaroSurface(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text('FINESTRA D\'AZIONE', style: FaroType.overline(palette.textMuted)),
                              const Spacer(),
                              Text('dal ${FaroFormat.shortDate(card.actionWindowStart)}', style: FaroType.number(size: 12, color: palette.textSecondary)),
                            ],
                          ),
                          const SizedBox(height: FaroSpace.x3),
                          DualZoneProgressBar(
                            progress: card.progressRatio,
                            actionZoneStart: card.actionZoneStartRatio,
                            statusColor: status,
                            height: 12,
                            showTodayLabel: true,
                          ),
                          const SizedBox(height: FaroSpace.x3),
                          Row(
                            children: [
                              Text(FaroFormat.shortDate(detail.cycleStart), style: FaroType.number(size: 11, color: palette.textMuted)),
                              const Spacer(),
                              Text(FaroFormat.shortDate(card.focusDate), style: FaroType.number(size: 11, color: palette.textMuted)),
                            ],
                          ),
                          if (card.isPromoCliff && card.postPromoAmountCents != null && card.amountCents != null) ...[
                            const SizedBox(height: FaroSpace.x4),
                            Container(
                              padding: const EdgeInsets.all(FaroSpace.x3),
                              decoration: BoxDecoration(
                                color: palette.statusActionWindow.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(FaroRadius.control),
                              ),
                              child: Row(
                                children: [
                                  Icon(LucideIcons.trendingUp, color: palette.statusActionWindow, size: 18),
                                  const SizedBox(width: FaroSpace.x3),
                                  Expanded(
                                    child: Text(
                                      'Promo Cliff: da ${FaroFormat.money(card.amountCents!)} a ${FaroFormat.money(card.postPromoAmountCents!)} il ${FaroFormat.shortDate(card.dueDate)}'
                                      '${card.annualPromoRiskCents != null ? ' · ${FaroFormat.money(card.annualPromoRiskCents!)} l\'anno se non agisci' : ''}',
                                      style: TextStyle(color: palette.statusActionWindow, fontWeight: FontWeight.w600, fontSize: 13),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (detail.warrantyEnd != null || detail.returnDeadline != null) ...[
                            const SizedBox(height: FaroSpace.x3),
                            Wrap(
                              spacing: FaroSpace.x2,
                              runSpacing: FaroSpace.x2,
                              children: [
                                if (detail.returnDeadline != null) _InfoChip(icon: LucideIcons.undo2, label: 'Reso fino al ${FaroFormat.shortDate(detail.returnDeadline!)}'),
                                if (detail.warrantyEnd != null) _InfoChip(icon: LucideIcons.shieldCheck, label: 'Garanzia fino al ${FaroFormat.shortDate(detail.warrantyEnd!)}'),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  _staggered(
                    1,
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SectionHeader(label: 'Action Kit'),
                        if (fields.isNotEmpty)
                          GridView.count(
                            crossAxisCount: 2,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            mainAxisSpacing: FaroSpace.x3,
                            crossAxisSpacing: FaroSpace.x3,
                            childAspectRatio: 2.3,
                            children: [for (final (label, value) in fields) CopyField(label: label, value: value)],
                          ),
                        const SizedBox(height: FaroSpace.x3),
                        Wrap(
                          spacing: FaroSpace.x2,
                          runSpacing: FaroSpace.x2,
                          children: [
                            if (detail.input.providerPhone != null)
                              FaroButton(
                                label: 'Chiama',
                                kind: FaroButtonKind.secondary,
                                icon: LucideIcons.phone,
                                onPressed: () => ref.read(linkServiceProvider).call(detail.input.providerPhone!),
                              ),
                            if (detail.input.actionUrl != null)
                              FaroButton(
                                label: 'Apri disdetta',
                                kind: FaroButtonKind.secondary,
                                icon: LucideIcons.externalLink,
                                onPressed: () => ref.read(linkServiceProvider).openUrl(detail.input.actionUrl!),
                              ),
                            FaroButton(
                              label: 'Genera Testo Pronto',
                              icon: LucideIcons.fileText,
                              onPressed: () => ActionKitSheet.show(context, itemId: card.id, kinds: detail.actionKits),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  _staggered(
                    2,
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SectionHeader(
                          label: 'Allegati & Prove',
                          trailing: TextButton.icon(
                            onPressed: _busy ? null : _addProof,
                            icon: const Icon(LucideIcons.plus, size: 16),
                            label: const Text('Aggiungi'),
                          ),
                        ),
                        if (detail.attachments.isEmpty)
                          Text('Nessuna prova allegata. Uno scatto allo scontrino lo salva prima che sbiadisca.', style: Theme.of(context).textTheme.bodySmall)
                        else
                          SizedBox(
                            height: 112,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: detail.attachments.length,
                              separatorBuilder: (_, _) => const SizedBox(width: FaroSpace.x3),
                              itemBuilder: (context, i) => _AttachmentThumb(attachment: detail.attachments[i]),
                            ),
                          ),
                      ],
                    ),
                  ),
                  _staggered(
                    3,
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SectionHeader(label: 'Timeline storica'),
                        if (detail.timeline.isEmpty)
                          Text('I cicli rinnovati compariranno qui con l\'aumento o il risparmio anno su anno.', style: Theme.of(context).textTheme.bodySmall)
                        else
                          for (final entry in detail.timeline) _TimelineRow(entry: entry),
                        if (detail.notes != null) ...[
                          const SectionHeader(label: 'Note'),
                          Text(detail.notes!, style: Theme.of(context).textTheme.bodyMedium),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (active)
          Positioned(
            left: FaroSpace.x4,
            right: FaroSpace.x4,
            bottom: MediaQuery.paddingOf(context).bottom + FaroSpace.x3,
            child: GlassPanel(
              borderRadius: FaroRadius.card,
              padding: const EdgeInsets.all(FaroSpace.x2),
              child: Row(
                children: [
                  if (card.recurrence != RecurrenceDto.none) ...[
                    Expanded(
                      child: FaroButton(
                        label: 'Rinnova & Archivia',
                        kind: FaroButtonKind.secondary,
                        icon: LucideIcons.refreshCw,
                        onPressed: _busy ? null : () => _renew(detail),
                      ),
                    ),
                    const SizedBox(width: FaroSpace.x2),
                  ],
                  Expanded(
                    child: FaroButton(
                      key: _resolveKey,
                      label: card.recurrence == RecurrenceDto.none ? 'Completa & Registra' : 'Disdici & Registra',
                      kind: FaroButtonKind.success,
                      icon: LucideIcons.badgeCheck,
                      onPressed: _busy ? null : () => _resolve(detail),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: palette.bgElevated2, borderRadius: BorderRadius.circular(FaroRadius.pill)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: palette.textSecondary),
          const SizedBox(width: 6),
          Text(label, style: FaroType.number(size: 12, color: palette.textPrimary)),
        ],
      ),
    );
  }
}

class _AttachmentThumb extends StatelessWidget {
  const _AttachmentThumb({required this.attachment});

  final AttachmentDto attachment;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final path = attachment.enhancedPath ?? attachment.localPath;
    final isPdf = attachment.kind == AttachmentKindDto.documentPdf;
    final file = File(path);
    return Semantics(
      button: true,
      label: 'Apri ${attachment.label ?? 'allegato'}',
      child: GestureDetector(
        onTap: () => AttachmentViewer.open(context, path: path, title: attachment.label ?? 'Allegato'),
        child: Container(
          width: 88,
          decoration: BoxDecoration(
            color: palette.bgElevated2,
            borderRadius: BorderRadius.circular(FaroRadius.control),
            border: Border.all(color: palette.borderHairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: isPdf || !file.existsSync()
              ? Icon(isPdf ? LucideIcons.fileText : LucideIcons.imageOff, color: palette.textSecondary)
              : Image.file(file, fit: BoxFit.cover, cacheWidth: 240),
        ),
      ),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.entry});

  final TimelineEntryDto entry;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final delta = entry.deltaCents;
    final deltaColor = delta == null ? palette.textMuted : (delta <= 0 ? palette.statusCalm : palette.statusUrgent);
    return TweenAnimationBuilder<double>(
      key: ValueKey('${entry.cycleStartDate}-${entry.amountPaidCents}'),
      tween: Tween(begin: 0, end: 1),
      duration: MotionScope.reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 420),
      curve: Curves.easeOutBack,
      builder: (context, t, child) => Opacity(opacity: t.clamp(0.0, 1.0), child: Transform.translate(offset: Offset((1 - t) * 24, 0), child: child)),
      child: Container(
        margin: const EdgeInsets.only(bottom: FaroSpace.x2),
        padding: const EdgeInsets.all(FaroSpace.x3),
        decoration: BoxDecoration(
          color: entry.isCurrent ? palette.bgElevated2 : palette.bgElevated1,
          borderRadius: BorderRadius.circular(FaroRadius.control),
          border: Border.all(color: entry.isCurrent ? palette.beaconGold.withValues(alpha: 0.4) : palette.borderHairline),
        ),
        child: Row(
          children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(color: entry.isCurrent ? palette.beaconGold : palette.textMuted, shape: BoxShape.circle)),
            const SizedBox(width: FaroSpace.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entry.label, style: Theme.of(context).textTheme.titleSmall),
                  Text('${FaroFormat.shortDate(entry.cycleStartDate)} → ${FaroFormat.shortDate(entry.cycleEndDate)}', style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(entry.amountPaidCents == null ? '—' : FaroFormat.money(entry.amountPaidCents!), style: FaroType.number(size: 14, color: palette.textPrimary)),
                if (delta != null)
                  Text(
                    '${FaroFormat.signedMoney(delta)}${entry.deltaPercent != null ? ' (${FaroFormat.percent(entry.deltaPercent!)})' : ''}',
                    style: FaroType.number(size: 11, color: deltaColor),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SavedDialog extends StatelessWidget {
  const _SavedDialog({required this.saved, required this.yearTotal});

  final int saved;
  final int yearTotal;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return Dialog(
      backgroundColor: palette.bgElevated1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FaroRadius.sheet)),
      child: Padding(
        padding: const EdgeInsets.all(FaroSpace.x6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.piggyBank, size: 36, color: palette.statusCalm),
            const SizedBox(height: FaroSpace.x3),
            Text('Risparmio registrato', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: FaroSpace.x3),
            RollingNumber(text: FaroFormat.money(saved), style: FaroType.number(size: 32, weight: FontWeight.w700, color: palette.statusCalm)),
            const SizedBox(height: FaroSpace.x2),
            Text('Quest\'anno: ${FaroFormat.money(yearTotal)}', style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: FaroSpace.x5),
            FaroButton(label: 'Perfetto', expand: true, onPressed: () => Navigator.of(context).pop()),
          ],
        ),
      ),
    );
  }
}
