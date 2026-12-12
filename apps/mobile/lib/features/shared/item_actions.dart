import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/providers.dart';
import '../../design_system/components.dart';
import '../../rust_bridge/api/types.dart';

/// Human message for errors coming from Rust (`AnyhowException.message`).
String describeError(Object error) {
  final text = error.toString();
  final cleaned = text.replaceFirst(RegExp(r'^AnyhowException\((.*)\)$', dotAll: true), r'$1');
  return cleaned.split('\n').first;
}

/// Swipe-right / primary action: recurring items renew, one-offs resolve.
Future<void> commitItem(BuildContext context, WidgetRef ref, ItemCard card) async {
  final gateway = ref.read(gatewayProvider);
  try {
    if (card.recurrence != RecurrenceDto.none) {
      final result = await gateway.renew(card.id);
      if (!context.mounted) return;
      final delta = result.deltaCents;
      showFaroSnack(
        context,
        delta == null || delta == 0
            ? 'Rinnovato · ciclo ${result.archivedLabel} archiviato'
            : 'Rinnovato · ${FaroFormat.signedMoney(delta)} rispetto al ciclo precedente',
      );
    } else {
      await gateway.resolve(card.id);
      if (!context.mounted) return;
      showFaroSnack(
        context,
        '${card.title} completato',
        actionLabel: 'Annulla',
        onAction: () => gateway.reactivate(card.id),
      );
    }
  } on Object catch (e) {
    if (context.mounted) showFaroSnack(context, describeError(e));
  }
}

/// Swipe-left: magnetic snooze (+1 / +3 / +7 days) with undo.
Future<void> snoozeItem(BuildContext context, WidgetRef ref, ItemCard card, int days) async {
  final gateway = ref.read(gatewayProvider);
  try {
    await gateway.snooze(card.id, days);
    if (!context.mounted) return;
    showFaroSnack(
      context,
      '${card.title} posticipato di $days ${days == 1 ? 'giorno' : 'giorni'}',
      actionLabel: 'Annulla',
      onAction: () => gateway.clearSnooze(card.id),
    );
  } on Object catch (e) {
    if (context.mounted) showFaroSnack(context, describeError(e));
  }
}
