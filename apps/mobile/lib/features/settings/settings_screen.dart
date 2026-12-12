import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/providers.dart';
import '../../design_system/components.dart';
import '../../design_system/theme.dart';
import '../../design_system/tokens.dart';
import '../../design_system/typography.dart';
import '../../motion/motion_scope.dart';
import '../../rust_bridge/api/types.dart';
import '../shared/item_actions.dart';

/// Tab 4 — Settings, security & portability.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _busy = false;

  Future<void> _set(String key, Object? value) async {
    try {
      await ref.read(preferencesProvider.notifier).set(key, value);
    } on Object catch (e) {
      if (mounted) showFaroSnack(context, describeError(e));
    }
  }

  Future<void> _toggleBiometric(bool enable) async {
    final bio = ref.read(biometricServiceProvider);
    if (enable) {
      if (!await bio.isAvailable()) {
        if (mounted) showFaroSnack(context, 'Biometria non disponibile su questo dispositivo');
        return;
      }
      if (!await bio.authenticate('Conferma per attivare il blocco biometrico di FARO')) return;
    }
    await ref.read(secureStoreProvider).write('biometric_lock', enable ? '1' : '0');
    await _set('biometricEnabled', enable);
  }

  Future<void> _toggleNotifications(bool enable) async {
    if (enable && !await ref.read(notificationServiceProvider).requestPermission()) {
      if (mounted) showFaroSnack(context, 'Permesso notifiche negato: abilitalo nelle impostazioni di sistema');
    }
    await _set('notificationsEnabled', enable);
    await _reschedule();
  }

  Future<void> _reschedule() async {
    final plan = await ref.read(gatewayProvider).notificationPlan(DateTime.now());
    final count = await ref.read(notificationServiceProvider).reschedule(plan);
    if (mounted) showFaroSnack(context, '$count avvisi programmati');
  }

  Future<void> _pickQuiet(PreferencesDto prefs, {required bool start}) async {
    final minute = start ? prefs.quietStartMinute : prefs.quietEndMinute;
    final picked = await showTimePicker(context: context, initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60));
    if (picked == null) return;
    final value = picked.hour * 60 + picked.minute;
    await _set('quietHours', {
      'enabled': prefs.quietHoursEnabled,
      'startMinute': start ? value : prefs.quietStartMinute,
      'endMinute': start ? prefs.quietEndMinute : value,
    });
  }

  Future<String?> _askPassphrase({required String title, required bool confirm}) async {
    final first = TextEditingController();
    final second = TextEditingController();
    String? error;
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: first, obscureText: true, decoration: const InputDecoration(labelText: 'Passphrase (min. 8 caratteri)')),
              if (confirm) ...[
                const SizedBox(height: FaroSpace.x3),
                TextField(controller: second, obscureText: true, decoration: const InputDecoration(labelText: 'Ripeti passphrase')),
              ],
              if (error != null) Padding(padding: const EdgeInsets.only(top: FaroSpace.x2), child: Text(error!, style: const TextStyle(color: Colors.redAccent))),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Annulla')),
            TextButton(
              onPressed: () {
                if (first.text.length < 8) {
                  setLocal(() => error = 'Almeno 8 caratteri');
                } else if (confirm && first.text != second.text) {
                  setLocal(() => error = 'Le passphrase non coincidono');
                } else {
                  Navigator.of(context).pop(first.text);
                }
              },
              child: const Text('OK'),
            ),
          ],
        ),
      ),
    );
    first.dispose();
    second.dispose();
    return result;
  }

  Future<void> _export() async {
    final passphrase = await _askPassphrase(title: 'Cifra il backup (Argon2id + AES-256-GCM)', confirm: true);
    if (passphrase == null) return;
    setState(() => _busy = true);
    try {
      final json = await ref.read(gatewayProvider).exportBackup(passphrase: passphrase);
      final files = ref.read(fileServiceProvider);
      final dir = await files.vaultDirectory();
      final file = File('${dir.path}${Platform.pathSeparator}faro-backup-${FaroFormat.isoDate(DateTime.now())}.faro.json');
      await file.writeAsString(json, flush: true);
      await files.shareFile(file.path, text: 'Backup cifrato FARO');
    } on Object catch (e) {
      if (mounted) showFaroSnack(context, describeError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    final picked = await ref.read(fileServiceProvider).pickBackup();
    if (picked == null) return;
    setState(() => _busy = true);
    try {
      final json = utf8.decode(picked.bytes);
      final gateway = ref.read(gatewayProvider);
      final info = await gateway.inspectBackup(json);
      String? passphrase;
      if (info.encrypted) {
        passphrase = await _askPassphrase(title: 'Passphrase del backup', confirm: false);
        if (passphrase == null) return;
      }
      final summary = await gateway.importBackup(json, passphrase: passphrase);
      if (mounted) showFaroSnack(context, 'Backup verificato e ripristinato: ${summary.items} schede');
    } on Object catch (e) {
      if (mounted) showFaroSnack(context, describeError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmDanger({required String title, required String message, required Future<void> Function() action}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Annulla')),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Conferma')),
        ],
      ),
    );
    if (ok == true) await action();
  }

  Future<void> _editHolder(PreferencesDto prefs) async {
    final h = prefs.holder;
    final controllers = {
      'fullName': TextEditingController(text: h.fullName ?? ''),
      'address': TextEditingController(text: h.address ?? ''),
      'city': TextEditingController(text: h.city ?? ''),
      'email': TextEditingController(text: h.email ?? ''),
      'phone': TextEditingController(text: h.phone ?? ''),
    };
    const labels = {'fullName': 'Nome e cognome', 'address': 'Indirizzo', 'city': 'Città', 'email': 'E-mail', 'phone': 'Telefono'};
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(FaroSpace.x5, FaroSpace.x5, FaroSpace.x5, MediaQuery.viewInsetsOf(context).bottom + FaroSpace.x5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Profilo documenti', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: FaroSpace.x2),
            Text('Serve solo a precompilare i testi dell\'Action Kit. Resta nel database locale.', style: Theme.of(context).textTheme.bodySmall),
            for (final entry in controllers.entries)
              Padding(
                padding: const EdgeInsets.only(top: FaroSpace.x3),
                child: TextField(controller: entry.value, decoration: InputDecoration(labelText: labels[entry.key])),
              ),
            const SizedBox(height: FaroSpace.x5),
            FaroButton(label: 'Salva profilo', expand: true, onPressed: () => Navigator.of(context).pop(true)),
          ],
        ),
      ),
    );
    if (saved == true) {
      String? v(String k) => controllers[k]!.text.trim().isEmpty ? null : controllers[k]!.text.trim();
      await _set('holder', {'fullName': v('fullName'), 'address': v('address'), 'city': v('city'), 'email': v('email'), 'phone': v('phone')});
    }
    for (final c in controllers.values) {
      c.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(preferencesProvider);
    final palette = FaroPalette.of(context);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: prefs.when(
          loading: () => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
          error: (e, _) => EmptyState(icon: LucideIcons.triangleAlert, title: 'Preferenze non disponibili', message: describeError(e)),
          data: (p) => AbsorbPointer(
            absorbing: _busy,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(FaroSpace.x4, FaroSpace.x4, FaroSpace.x4, 140),
              children: [
                Semantics(header: true, child: Text('Impostazioni', style: Theme.of(context).textTheme.displayMedium)),
                const SizedBox(height: FaroSpace.x1),
                Row(
                  children: [
                    Icon(LucideIcons.shieldCheck, size: 14, color: palette.statusCalm),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text('100% local-first · zero login · zero tracking', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: palette.statusCalm)),
                    ),
                  ],
                ),
                const SectionHeader(label: 'Sicurezza'),
                _Group(children: [
                  SwitchListTile(
                    secondary: const Icon(LucideIcons.fingerprint),
                    title: const Text('Blocco biometrico'),
                    subtitle: const Text('Face ID / impronta all\'apertura e al rientro'),
                    value: p.biometricEnabled,
                    onChanged: _toggleBiometric,
                  ),
                  const ListTile(
                    leading: Icon(LucideIcons.eyeOff),
                    title: Text('Privacy Curtain'),
                    subtitle: Text('Sempre attiva: il multitasking mostra solo un velo sfocato'),
                  ),
                ]),
                const SectionHeader(label: 'Notifiche'),
                _Group(children: [
                  SwitchListTile(
                    secondary: const Icon(LucideIcons.bellRing),
                    title: const Text('Avvisi Finestre d\'Azione'),
                    subtitle: const Text('Apertura finestra · metà finestra · 24 ore prima'),
                    value: p.notificationsEnabled,
                    onChanged: _toggleNotifications,
                  ),
                  SwitchListTile(
                    secondary: const Icon(LucideIcons.moon),
                    title: const Text('Ore di Quiete'),
                    value: p.quietHoursEnabled,
                    onChanged: (v) => _set('quietHours', {'enabled': v, 'startMinute': p.quietStartMinute, 'endMinute': p.quietEndMinute}),
                  ),
                  ListTile(
                    leading: const Icon(LucideIcons.clock3),
                    title: const Text('Dalle · alle'),
                    trailing: Text(
                      '${_hhmm(p.quietStartMinute)} – ${_hhmm(p.quietEndMinute)}',
                      style: FaroType.number(size: 14, color: palette.textPrimary),
                    ),
                    onTap: () async {
                      await _pickQuiet(p, start: true);
                      final updated = ref.read(preferencesProvider).value;
                      if (updated != null && mounted) await _pickQuiet(updated, start: false);
                    },
                  ),
                  ListTile(
                    leading: const Icon(LucideIcons.send),
                    title: const Text('Invia notifica di prova'),
                    onTap: () => ref.read(notificationServiceProvider).showTest(),
                  ),
                  ListTile(
                    leading: const Icon(LucideIcons.calendarClock),
                    title: const Text('Riprogramma ora gli avvisi'),
                    onTap: _reschedule,
                  ),
                ]),
                const SectionHeader(label: 'Aspetto & Movimento'),
                _Group(children: [
                  Padding(
                    padding: const EdgeInsets.all(FaroSpace.x3),
                    child: SegmentedButton<FaroThemeChoice>(
                      segments: [
                        for (final t in FaroThemeChoice.values) ButtonSegment(value: t, label: Text(t.label, style: const TextStyle(fontSize: 12))),
                      ],
                      selected: {FaroThemeChoice.fromCode(p.theme)},
                      onSelectionChanged: (s) {
                        Haptics.selection(context);
                        _set('theme', s.first.code);
                      },
                    ),
                  ),
                  ListTile(
                    leading: const Icon(LucideIcons.euro),
                    title: const Text('Valuta'),
                    trailing: DropdownButton<String>(
                      value: p.currency,
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(value: 'EUR', child: Text('EUR €')),
                        DropdownMenuItem(value: 'USD', child: Text(r'USD $')),
                        DropdownMenuItem(value: 'GBP', child: Text('GBP £')),
                        DropdownMenuItem(value: 'CHF', child: Text('CHF')),
                      ],
                      onChanged: (v) => v == null ? null : _set('currency', v),
                    ),
                  ),
                  SwitchListTile(
                    secondary: const Icon(LucideIcons.wind),
                    title: const Text('Riduci Movimento'),
                    subtitle: const Text('Molle e shader diventano dissolvenze da 150 ms'),
                    value: p.reduceMotion,
                    onChanged: (v) => _set('reduceMotion', v),
                  ),
                  SwitchListTile(
                    secondary: const Icon(LucideIcons.vibrate),
                    title: const Text('Aptica'),
                    value: p.hapticsEnabled,
                    onChanged: (v) => _set('hapticsEnabled', v),
                  ),
                ]),
                const SectionHeader(label: 'Portabilità'),
                _Group(children: [
                  ListTile(
                    leading: const Icon(LucideIcons.download),
                    title: const Text('Esporta backup cifrato'),
                    subtitle: const Text('Argon2id (19 MiB, t=2) → AES-256-GCM, salt e nonce nuovi'),
                    onTap: _export,
                  ),
                  ListTile(
                    leading: const Icon(LucideIcons.upload),
                    title: const Text('Importa backup'),
                    subtitle: const Text('Integrità verificata (AEAD) prima del ripristino'),
                    onTap: _import,
                  ),
                  ListTile(
                    leading: const Icon(LucideIcons.idCard),
                    title: const Text('Profilo documenti'),
                    subtitle: Text(p.holder.fullName ?? 'Per precompilare disdette e richieste'),
                    onTap: () => _editHolder(p),
                  ),
                ]),
                const SectionHeader(label: 'Dati demo'),
                _Group(children: [
                  ListTile(
                    leading: const Icon(LucideIcons.rotateCcw),
                    title: const Text('Ripristina i 12 esempi reali'),
                    onTap: () => _confirmDanger(
                      title: 'Ripristinare i dati demo?',
                      message: 'Le schede attuali saranno sostituite dai 12 esempi italiani.',
                      action: () async {
                        await ref.read(gatewayProvider).resetDemo();
                        if (context.mounted) showFaroSnack(context, 'Dati demo ripristinati');
                      },
                    ),
                  ),
                  ListTile(
                    leading: Icon(LucideIcons.trash2, color: palette.statusUrgent),
                    title: Text('Svuota tutto', style: TextStyle(color: palette.statusUrgent)),
                    onTap: () => _confirmDanger(
                      title: 'Svuotare il vault?',
                      message: 'Tutte le schede, lo storico e i risparmi verranno eliminati da questo dispositivo.',
                      action: () async {
                        await ref.read(gatewayProvider).clearAll();
                        if (context.mounted) showFaroSnack(context, 'Vault svuotato');
                      },
                    ),
                  ),
                ]),
                const SectionHeader(label: 'Motore'),
                Text(
                  'faro-core ${ref.read(gatewayProvider).engineVersion()} · Rust + SQLite (WAL) via flutter_rust_bridge 2.13 · Impeller',
                  style: FaroType.number(size: 11, color: palette.textMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _hhmm(int minute) => '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';
}

class _Group extends StatelessWidget {
  const _Group({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return FaroSurface(
      padding: const EdgeInsets.symmetric(vertical: FaroSpace.x1),
      child: Column(children: children),
    );
  }
}
