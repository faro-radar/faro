import 'package:material_ui/material_ui.dart';

import '../../design_system/components.dart';
import '../../design_system/tokens.dart';
import '../../rust_bridge/api/types.dart';

/// Edits the data used to pre-fill Action Kit letters. Completes with the
/// values to store (empty fields become null), or null when dismissed.
class HolderSheet extends StatefulWidget {
  const HolderSheet({super.key, required this.holder});

  final HolderDto holder;

  static Future<Map<String, String?>?> show(BuildContext context, HolderDto holder) => showModalBottomSheet<Map<String, String?>>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => HolderSheet(holder: holder),
      );

  @override
  State<HolderSheet> createState() => _HolderSheetState();
}

class _HolderSheetState extends State<HolderSheet> {
  static const _labels = {
    'fullName': 'Nome e cognome',
    'address': 'Indirizzo',
    'city': 'Città',
    'email': 'E-mail',
    'phone': 'Telefono',
  };

  late final Map<String, TextEditingController> _fields = {
    'fullName': TextEditingController(text: widget.holder.fullName),
    'address': TextEditingController(text: widget.holder.address),
    'city': TextEditingController(text: widget.holder.city),
    'email': TextEditingController(text: widget.holder.email),
    'phone': TextEditingController(text: widget.holder.phone),
  };

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _save() {
    Navigator.of(context).pop({
      for (final MapEntry(:key, :value) in _fields.entries) key: value.text.trim().isEmpty ? null : value.text.trim(),
    });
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
            Text('Profilo documenti', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: FaroSpace.x2),
            Text(
              'Serve solo a precompilare i testi dell\'Action Kit. Resta nel database locale.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            for (final MapEntry(:key, :value) in _fields.entries)
              Padding(
                padding: const EdgeInsets.only(top: FaroSpace.x3),
                child: TextField(
                  controller: value,
                  keyboardType: switch (key) {
                    'email' => TextInputType.emailAddress,
                    'phone' => TextInputType.phone,
                    _ => TextInputType.text,
                  },
                  decoration: InputDecoration(labelText: _labels[key]),
                ),
              ),
            const SizedBox(height: FaroSpace.x5),
            FaroButton(label: 'Salva profilo', expand: true, onPressed: _save),
          ],
        ),
      ),
    );
  }
}
