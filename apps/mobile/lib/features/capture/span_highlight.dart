import 'package:material_ui/material_ui.dart';

import '../../design_system/tokens.dart';
import '../../rust_bridge/api/types.dart';

/// Color of each kind of recognized fragment (shared by chips and the
/// in-field highlight).
Color spanColor(FaroPalette palette, SpanKindDto kind) => switch (kind) {
      SpanKindDto.amount => palette.beaconGold,
      SpanKindDto.promoAmount => palette.statusActionWindow,
      SpanKindDto.dueDate => palette.statusApproaching,
      SpanKindDto.purchaseDate => FaroCategoryColors.warranty,
      SpanKindDto.notice => palette.statusCalm,
      SpanKindDto.warranty => FaroCategoryColors.warranty,
      SpanKindDto.returnWindow => FaroCategoryColors.warranty,
      SpanKindDto.trial => FaroCategoryColors.subscription,
      SpanKindDto.recurrence => FaroCategoryColors.home,
      SpanKindDto.category => FaroCategoryColors.identity,
      SpanKindDto.provider => palette.textPrimary,
      SpanKindDto.pack => FaroCategoryColors.vehicle,
    };

/// Text controller that paints the Rust token spans (UTF-16 offsets) as soft
/// highlighted backgrounds directly inside the input field.
class SpanHighlightController extends TextEditingController {
  SpanHighlightController({super.text});

  List<TokenSpanDto> _spans = const [];
  FaroPalette _palette = FaroPalette.obsidianStudio;

  void applySpans(List<TokenSpanDto> spans, FaroPalette palette) {
    _spans = spans;
    _palette = palette;
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final value = text;
    if (_spans.isEmpty || (withComposing && value.isNotEmpty && this.value.composing.isValid)) {
      return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    }
    final children = <TextSpan>[];
    var cursor = 0;
    for (final span in _spans) {
      final start = span.start.clamp(0, value.length);
      final end = span.end.clamp(start, value.length);
      if (start < cursor) continue;
      if (start > cursor) children.add(TextSpan(text: value.substring(cursor, start)));
      final color = spanColor(_palette, span.kind);
      children.add(
        TextSpan(
          text: value.substring(start, end),
          style: TextStyle(
            backgroundColor: color.withValues(alpha: 0.14),
            color: span.kind == SpanKindDto.provider ? null : _palette.ink(color),
            fontWeight: FontWeight.w700,
          ),
        ),
      );
      cursor = end;
    }
    if (cursor < value.length) children.add(TextSpan(text: value.substring(cursor)));
    return TextSpan(style: style, children: children);
  }
}
