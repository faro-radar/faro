import 'package:material_ui/material_ui.dart';

import '../../design_system/tokens.dart';

/// Asks for the vault passphrase (twice when [confirm] is set, for exports).
/// Completes with null when cancelled; the passphrase is never stored.
class PassphraseDialog extends StatefulWidget {
  const PassphraseDialog({super.key, required this.title, required this.confirm});

  static const minLength = 8;

  final String title;
  final bool confirm;

  static Future<String?> show(BuildContext context, {required String title, required bool confirm}) => showDialog<String>(
        context: context,
        builder: (_) => PassphraseDialog(title: title, confirm: confirm),
      );

  @override
  State<PassphraseDialog> createState() => _PassphraseDialogState();
}

class _PassphraseDialogState extends State<PassphraseDialog> {
  final TextEditingController _first = TextEditingController();
  final TextEditingController _second = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  void _submit() {
    if (_first.text.length < PassphraseDialog.minLength) {
      setState(() => _error = 'Almeno ${PassphraseDialog.minLength} caratteri');
    } else if (widget.confirm && _first.text != _second.text) {
      setState(() => _error = 'Le passphrase non coincidono');
    } else {
      Navigator.of(context).pop(_first.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _first,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(labelText: 'Passphrase (min. ${PassphraseDialog.minLength} caratteri)'),
          ),
          if (widget.confirm) ...[
            const SizedBox(height: FaroSpace.x3),
            TextField(
              controller: _second,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: 'Ripeti passphrase'),
            ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: FaroSpace.x2),
              child: Semantics(
                liveRegion: true,
                child: Text(_error!, style: TextStyle(color: FaroPalette.of(context).statusUrgent)),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Annulla')),
        TextButton(onPressed: _submit, child: const Text('OK')),
      ],
    );
  }
}
