import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../design_system/components.dart';
import '../../design_system/tokens.dart';

/// Confirmation returned by [AmountSheet]: `cents` is null when the user
/// confirmed without an amount.
class AmountConfirmation {
  const AmountConfirmation(this.cents);

  final int? cents;
}

/// Bottom sheet asking to confirm an action with an optional euro amount
/// (renewal price, registered saving).
///
/// The sheet owns its text controller, so it stays valid for the whole exit
/// animation. Completes with null when dismissed.
class AmountSheet extends StatefulWidget {
  const AmountSheet({
    super.key,
    required this.title,
    required this.message,
    required this.fieldLabel,
    required this.confirmLabel,
    required this.confirmIcon,
    this.confirmKind = FaroButtonKind.primary,
    this.initialCents,
  });

  final String title;
  final String message;
  final String fieldLabel;
  final String confirmLabel;
  final IconData confirmIcon;
  final FaroButtonKind confirmKind;
  final int? initialCents;

  static Future<AmountConfirmation?> show(BuildContext context, AmountSheet sheet) => showModalBottomSheet<AmountConfirmation>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => sheet,
      );

  @override
  State<AmountSheet> createState() => _AmountSheetState();
}

class _AmountSheetState extends State<AmountSheet> {
  late final TextEditingController _amount = TextEditingController(
    text: widget.initialCents == null ? '' : FaroFormat.moneyInput(widget.initialCents!),
  );
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _confirm() {
    final text = _amount.text.trim();
    final cents = FaroFormat.parseMoneyInput(text);
    if (text.isNotEmpty && cents == null) {
      setState(() => _error = 'Importo non valido: scrivi ad esempio 24,90');
      return;
    }
    Navigator.of(context).pop(AmountConfirmation(cents));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(FaroSpace.x5, FaroSpace.x5, FaroSpace.x5, MediaQuery.viewInsetsOf(context).bottom + FaroSpace.x5),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: FaroSpace.x2),
            Text(widget.message, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: FaroSpace.x4),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: widget.fieldLabel, errorText: _error),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _confirm(),
            ),
            const SizedBox(height: FaroSpace.x5),
            FaroButton(label: widget.confirmLabel, kind: widget.confirmKind, icon: widget.confirmIcon, expand: true, onPressed: _confirm),
          ],
        ),
      ),
    );
  }
}
