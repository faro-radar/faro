import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/providers.dart';
import '../../design_system/components.dart';
import '../../design_system/theme.dart';
import '../../design_system/tokens.dart';
import '../../design_system/typography.dart';
import '../../motion/dual_zone_bar.dart';
import '../../motion/motion_scope.dart';
import '../../rust_bridge/api/types.dart';
import '../shared/item_actions.dart';

const categoryLabels = {
  CategoryDto.identityDocument: 'Documenti',
  CategoryDto.warrantyReturn: 'Garanzie & Resi',
  CategoryDto.subscriptionTrial: 'Abbonamenti & Prove',
  CategoryDto.contractPromo: 'Contratti & Promo',
  CategoryDto.vehicleAsset: 'Auto & Moto',
  CategoryDto.homeMaintenance: 'Casa',
  CategoryDto.healthRecurring: 'Salute',
  CategoryDto.custom: 'Altro',
};

const recurrenceLabels = {
  RecurrenceDto.none: 'Una tantum',
  RecurrenceDto.monthly: 'Mensile',
  RecurrenceDto.quarterly: 'Trimestrale',
  RecurrenceDto.semiannual: 'Semestrale',
  RecurrenceDto.annual: 'Annuale',
  RecurrenceDto.biennial: 'Biennale',
  RecurrenceDto.customDays: 'Ogni N giorni',
};

/// Complete editor for an item, with a live Rust-evaluated preview at the top.
/// Used by templates, chip refinement, receipt capture and "Modifica".
class ItemFormSheet extends ConsumerStatefulWidget {
  const ItemFormSheet({super.key, required this.initial, this.itemId, this.ruleNote, this.onSaved});

  final ItemInput initial;
  final int? itemId;
  final String? ruleNote;
  final ValueChanged<ItemCard>? onSaved;

  static Future<ItemCard?> show(BuildContext context, {required ItemInput initial, int? itemId, String? ruleNote}) {
    return showModalBottomSheet<ItemCard>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => ItemFormSheet(initial: initial, itemId: itemId, ruleNote: ruleNote),
    );
  }

  @override
  ConsumerState<ItemFormSheet> createState() => _ItemFormSheetState();
}

class _ItemFormSheetState extends ConsumerState<ItemFormSheet> {
  late ItemInput _input = widget.initial;
  late final _title = TextEditingController(text: widget.initial.title);
  late final _provider = TextEditingController(text: widget.initial.provider ?? '');
  late final _amount = TextEditingController(text: _money(widget.initial.amountCents));
  late final _postPromo = TextEditingController(text: _money(widget.initial.postPromoAmountCents));
  late final _customer = TextEditingController(text: widget.initial.customerCode ?? '');
  late final _serial = TextEditingController(text: widget.initial.serialNumber ?? '');
  late final _policy = TextEditingController(text: widget.initial.policyOrDocNumber ?? '');
  late final _phone = TextEditingController(text: widget.initial.providerPhone ?? '');
  late final _url = TextEditingController(text: widget.initial.actionUrl ?? '');
  late final _notes = TextEditingController(text: widget.initial.notes ?? '');
  bool _saving = false;
  String? _error;

  static String _money(int? cents) =>
      cents == null ? '' : FaroFormat.money(cents).replaceFirst('€ ', '').replaceAll('.', '');

  @override
  void dispose() {
    for (final c in [_title, _provider, _amount, _postPromo, _customer, _serial, _policy, _phone, _url, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _clean(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  ItemInput _compose() => ItemInput(
        spaceId: _input.spaceId,
        title: _title.text.trim(),
        provider: _clean(_provider),
        category: _input.category,
        purchaseDate: _input.purchaseDate,
        dueDate: _input.dueDate,
        noticePeriodDays: _input.noticePeriodDays,
        returnWindowDays: _input.returnWindowDays,
        warrantyMonths: _input.warrantyMonths,
        recurrence: _input.recurrence,
        recurrenceIntervalDays: _input.recurrenceIntervalDays,
        amountCents: FaroFormat.parseMoneyInput(_amount.text),
        currency: _input.currency,
        isPromoCliff: _input.isPromoCliff,
        postPromoAmountCents: _input.isPromoCliff ? FaroFormat.parseMoneyInput(_postPromo.text) : null,
        serialNumber: _clean(_serial),
        customerCode: _clean(_customer),
        policyOrDocNumber: _clean(_policy),
        providerPhone: _clean(_phone),
        providerEmail: _input.providerEmail,
        actionUrl: _clean(_url),
        notes: _clean(_notes),
        tags: _input.tags,
        travelPack: _input.travelPack,
        emergencyPack: _input.emergencyPack,
      );

  ItemInput _copy({
    int? spaceId,
    CategoryDto? category,
    String? dueDate,
    String? purchaseDate,
    bool clearPurchase = false,
    int? notice,
    RecurrenceDto? recurrence,
    int? warranty,
    int? returnDays,
    bool? promo,
    bool? travel,
    bool? emergency,
  }) {
    final base = _compose();
    return ItemInput(
      spaceId: spaceId ?? base.spaceId,
      title: base.title,
      provider: base.provider,
      category: category ?? base.category,
      purchaseDate: clearPurchase ? null : (purchaseDate ?? base.purchaseDate),
      dueDate: dueDate ?? base.dueDate,
      noticePeriodDays: notice ?? base.noticePeriodDays,
      returnWindowDays: returnDays == 0 ? null : (returnDays ?? base.returnWindowDays),
      warrantyMonths: warranty == 0 ? null : (warranty ?? base.warrantyMonths),
      recurrence: recurrence ?? base.recurrence,
      recurrenceIntervalDays: (recurrence ?? base.recurrence) == RecurrenceDto.customDays
          ? (base.recurrenceIntervalDays ?? 30)
          : null,
      amountCents: base.amountCents,
      currency: base.currency,
      isPromoCliff: promo ?? base.isPromoCliff,
      postPromoAmountCents: (promo ?? base.isPromoCliff) ? base.postPromoAmountCents : null,
      serialNumber: base.serialNumber,
      customerCode: base.customerCode,
      policyOrDocNumber: base.policyOrDocNumber,
      providerPhone: base.providerPhone,
      providerEmail: base.providerEmail,
      actionUrl: base.actionUrl,
      notes: base.notes,
      tags: base.tags,
      travelPack: travel ?? base.travelPack,
      emergencyPack: emergency ?? base.emergencyPack,
    );
  }

  Future<void> _pickDate({required bool purchase}) async {
    final initial = FaroFormat.parseIso(purchase ? (_input.purchaseDate ?? _input.dueDate) : _input.dueDate);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1990),
      lastDate: DateTime(2100),
      helpText: purchase ? 'Data di acquisto' : 'Data critica',
    );
    if (picked == null) return;
    setState(() {
      _input = purchase
          ? _copy(purchaseDate: FaroFormat.isoDate(picked))
          : _copy(dueDate: FaroFormat.isoDate(picked));
    });
  }

  Future<void> _save() async {
    final input = _compose();
    if (input.title.isEmpty) {
      setState(() => _error = 'Dai un nome a questa scadenza');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final gateway = ref.read(gatewayProvider);
    try {
      final card = widget.itemId == null ? await gateway.createItem(input) : await gateway.updateItem(widget.itemId!, input);
      if (!mounted) return;
      Haptics.medium(context);
      widget.onSaved?.call(card);
      Navigator.of(context).pop(card);
    } on Object catch (e) {
      setState(() {
        _saving = false;
        _error = describeError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final text = Theme.of(context).textTheme;
    final today = ref.watch(todayProvider);
    final gateway = ref.watch(gatewayProvider);
    ItemCard? preview;
    String? previewError;
    try {
      preview = gateway.previewCard(_compose().title.isEmpty ? _copy() : _compose(), today);
    } on Object catch (e) {
      previewError = describeError(e);
    }
    final spaces = ref.watch(horizonProvider).value?.spaces ?? const <SpaceDto>[];

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.92,
        maxChildSize: 0.96,
        builder: (context, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(FaroSpace.x5, FaroSpace.x3, FaroSpace.x5, FaroSpace.x8),
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: palette.borderHairline, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: FaroSpace.x4),
            Text(widget.itemId == null ? 'Nuova scadenza' : 'Modifica', style: text.headlineMedium),
            if (widget.ruleNote != null) ...[
              const SizedBox(height: FaroSpace.x2),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(LucideIcons.lightbulb, size: 16, color: palette.beaconGold),
                  const SizedBox(width: FaroSpace.x2),
                  Expanded(child: Text(widget.ruleNote!, style: text.bodySmall)),
                ],
              ),
            ],
            const SizedBox(height: FaroSpace.x4),
            if (preview != null) _Preview(card: preview) else if (previewError != null) Text(previewError, style: TextStyle(color: palette.ink(palette.statusUrgent))),
            const SizedBox(height: FaroSpace.x4),
            _field('Titolo', _title, hint: 'Es. Fibra Fastweb', onChanged: (_) => setState(() {})),
            _field('Fornitore', _provider, hint: 'Es. Fastweb, MediaWorld'),
            _label('Categoria'),
            Wrap(
              spacing: FaroSpace.x2,
              runSpacing: FaroSpace.x2,
              children: [
                for (final entry in categoryLabels.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: _input.category == entry.key,
                    onSelected: (_) => setState(() => _input = _copy(category: entry.key)),
                  ),
              ],
            ),
            if (spaces.isNotEmpty) ...[
              _label('Spazio'),
              Wrap(
                spacing: FaroSpace.x2,
                runSpacing: FaroSpace.x2,
                children: [
                  for (final s in spaces)
                    ChoiceChip(
                      label: Text(s.name),
                      selected: _input.spaceId == s.id,
                      onSelected: (_) => setState(() => _input = _copy(spaceId: s.id)),
                    ),
                ],
              ),
            ],
            _label('Date'),
            Row(
              children: [
                Expanded(
                  child: _DateButton(
                    label: 'Data critica',
                    value: FaroFormat.shortDate(_input.dueDate),
                    onTap: () => _pickDate(purchase: false),
                  ),
                ),
                const SizedBox(width: FaroSpace.x3),
                Expanded(
                  child: _DateButton(
                    label: 'Acquisto',
                    value: _input.purchaseDate == null ? '—' : FaroFormat.shortDate(_input.purchaseDate!),
                    onTap: () => _pickDate(purchase: true),
                    onClear: _input.purchaseDate == null ? null : () => setState(() => _input = _copy(clearPurchase: true)),
                  ),
                ),
              ],
            ),
            _stepper('Preavviso (Finestra d\'Azione)', _input.noticePeriodDays, 'gg', (v) => setState(() => _input = _copy(notice: v)), max: 365),
            _stepper('Garanzia', _input.warrantyMonths ?? 0, 'mesi', (v) => setState(() => _input = _copy(warranty: v)), max: 120),
            _stepper('Finestra di reso', _input.returnWindowDays ?? 0, 'gg', (v) => setState(() => _input = _copy(returnDays: v)), max: 90),
            _label('Ricorrenza'),
            Wrap(
              spacing: FaroSpace.x2,
              runSpacing: FaroSpace.x2,
              children: [
                for (final entry in recurrenceLabels.entries.where((e) => e.key != RecurrenceDto.customDays))
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: _input.recurrence == entry.key,
                    onSelected: (_) => setState(() => _input = _copy(recurrence: entry.key)),
                  ),
              ],
            ),
            _field('Importo per periodo (€)', _amount, hint: '24,90', keyboard: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {})),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Promo Cliff'),
              subtitle: const Text('Il prezzo aumenta alla data critica'),
              value: _input.isPromoCliff,
              onChanged: (v) => setState(() => _input = _copy(promo: v)),
            ),
            if (_input.isPromoCliff)
              _field('Prezzo dopo la promo (€)', _postPromo, hint: '39,90', keyboard: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {})),
            _label('Action Kit'),
            _field('Codice cliente / ordine', _customer, mono: true),
            _field('Numero di serie', _serial, mono: true),
            _field('Polizza / numero documento', _policy, mono: true),
            _field('Telefono assistenza', _phone, keyboard: TextInputType.phone),
            _field('Link disdetta / area clienti', _url, keyboard: TextInputType.url),
            _field('Note', _notes, maxLines: 3),
            _label('Quick Access Packs'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: Icon(LucideIcons.plane, color: palette.textSecondary),
              title: const Text('Travel Pack'),
              value: _input.travelPack,
              onChanged: (v) => setState(() => _input = _copy(travel: v)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: Icon(LucideIcons.lifeBuoy, color: palette.textSecondary),
              title: const Text('Emergency / Assistenza Pack'),
              value: _input.emergencyPack,
              onChanged: (v) => setState(() => _input = _copy(emergency: v)),
            ),
            if (_error != null) ...[
              const SizedBox(height: FaroSpace.x3),
              Text(_error!, style: TextStyle(color: palette.ink(palette.statusUrgent), fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: FaroSpace.x5),
            FaroButton(
              label: _saving ? 'Salvataggio…' : (widget.itemId == null ? 'Salva sul Radar' : 'Salva modifiche'),
              icon: LucideIcons.check,
              expand: true,
              onPressed: _saving ? null : _save,
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(String label) => Padding(
        padding: const EdgeInsets.only(top: FaroSpace.x5, bottom: FaroSpace.x2),
        child: Text(label.toUpperCase(), style: FaroType.overline(FaroPalette.of(context).textSecondary)),
      );

  Widget _field(
    String label,
    TextEditingController controller, {
    String? hint,
    TextInputType? keyboard,
    bool mono = false,
    int maxLines = 1,
    ValueChanged<String>? onChanged,
  }) =>
      Padding(
        padding: const EdgeInsets.only(top: FaroSpace.x3),
        child: TextField(
          controller: controller,
          keyboardType: keyboard,
          maxLines: maxLines,
          onChanged: onChanged,
          style: mono ? FaroType.number(size: 15, color: FaroPalette.of(context).textPrimary) : null,
          decoration: InputDecoration(labelText: label, hintText: hint),
        ),
      );

  Widget _stepper(String label, int value, String unit, ValueChanged<int> onChanged, {required int max}) {
    final palette = FaroPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: FaroSpace.x3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: Theme.of(context).textTheme.titleSmall)),
          IconButton(
            tooltip: 'Diminuisci $label',
            onPressed: value <= 0 ? null : () => onChanged((value - 1).clamp(0, max)),
            icon: const Icon(LucideIcons.minus, size: 18),
          ),
          SizedBox(
            width: 72,
            child: Text(
              value == 0 ? '—' : '$value $unit',
              textAlign: TextAlign.center,
              style: FaroType.number(size: 15, color: palette.textPrimary),
            ),
          ),
          IconButton(
            tooltip: 'Aumenta $label',
            onPressed: value >= max ? null : () => onChanged((value + 1).clamp(0, max)),
            icon: const Icon(LucideIcons.plus, size: 18),
          ),
        ],
      ),
    );
  }
}

class _DateButton extends StatelessWidget {
  const _DateButton({required this.label, required this.value, required this.onTap, this.onClear});

  final String label;
  final String value;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return Semantics(
      button: true,
      label: '$label: $value',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(FaroRadius.control),
        child: Container(
          padding: const EdgeInsets.all(FaroSpace.x3),
          decoration: BoxDecoration(
            color: palette.bgElevated2,
            borderRadius: BorderRadius.circular(FaroRadius.control),
            border: Border.all(color: palette.borderHairline),
          ),
          child: Row(
            children: [
              Icon(LucideIcons.calendarDays, size: 16, color: palette.textSecondary),
              const SizedBox(width: FaroSpace.x2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: FaroType.overline(palette.textSecondary)),
                    const SizedBox(height: 2),
                    Text(value, style: FaroType.number(size: 14, color: palette.textPrimary)),
                  ],
                ),
              ),
              if (onClear != null)
                GestureDetector(onTap: onClear, child: Icon(LucideIcons.x, size: 16, color: palette.textMuted)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.card});

  final ItemCard card;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final color = palette.statusColor(card.status);
    return FaroSurface(
      color: palette.bgElevated2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusPill(status: card.status, label: card.statusLabel),
              const Spacer(),
              Text(
                'Finestra dal ${FaroFormat.shortDate(card.actionWindowStart)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: FaroSpace.x3),
          Text(card.headline, style: TextStyle(color: FaroPalette.of(context).ink(color), fontWeight: FontWeight.w700)),
          const SizedBox(height: FaroSpace.x3),
          DualZoneProgressBar(
            progress: card.progressRatio,
            actionZoneStart: card.actionZoneStartRatio,
            statusColor: color,
            showTodayLabel: true,
          ),
        ],
      ),
    );
  }
}
