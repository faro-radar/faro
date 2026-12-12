/// Italian formatting helpers, identical to faro-core's Rust formatting.
abstract final class FaroFormat {
  static const _monthsShort = ['gen', 'feb', 'mar', 'apr', 'mag', 'giu', 'lug', 'ago', 'set', 'ott', 'nov', 'dic'];
  static const _monthsLong = [
    'gennaio', 'febbraio', 'marzo', 'aprile', 'maggio', 'giugno',
    'luglio', 'agosto', 'settembre', 'ottobre', 'novembre', 'dicembre',
  ];

  static String _symbol(String currency) => switch (currency) {
        'EUR' => '€',
        'USD' => r'$',
        'GBP' => '£',
        _ => currency,
      };

  static String _group(int units) {
    final digits = units.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }

  /// `€ 1.234,56`
  static String money(int cents, {String currency = 'EUR'}) {
    final negative = cents < 0;
    final abs = cents.abs();
    final fraction = (abs % 100).toString().padLeft(2, '0');
    return '${negative ? '-' : ''}${_symbol(currency)} ${_group(abs ~/ 100)},$fraction';
  }

  /// `€ 1.235` (rounded to whole units).
  static String moneyShort(int cents, {String currency = 'EUR'}) {
    final negative = cents < 0;
    final units = (cents.abs() + 50) ~/ 100;
    return '${negative ? '-' : ''}${_symbol(currency)} ${_group(units)}';
  }

  /// `+€ 15,00` / `-€ 64,00` for deltas.
  static String signedMoney(int cents, {String currency = 'EUR'}) =>
      '${cents > 0 ? '+' : ''}${money(cents, currency: currency)}';

  /// Keeps `+€ 15,00/mese` on one line when a sentence wraps.
  static String keepAmounts(String text) => text.replaceAll('€ ', '€\u00A0').replaceAll('/', '/\u2060');

  static String percent(double value, {int decimals = 1}) {
    final text = value.abs().toStringAsFixed(decimals).replaceAll('.', ',');
    return '${value > 0 ? '+' : value < 0 ? '-' : ''}$text%';
  }

  static String isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String isoDateTime(DateTime d) =>
      '${isoDate(d)}T${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:${d.second.toString().padLeft(2, '0')}';

  static DateTime parseIso(String iso) {
    final parts = iso.split('-');
    return DateTime(int.parse(parts[0]), int.parse(parts[1]), int.parse(parts[2]));
  }

  /// `15 nov 2027`
  static String shortDate(String iso) {
    final d = parseIso(iso);
    return '${d.day} ${_monthsShort[d.month - 1]} ${d.year}';
  }

  /// `15 novembre 2027`
  static String longDate(String iso) {
    final d = parseIso(iso);
    return '${d.day} ${_monthsLong[d.month - 1]} ${d.year}';
  }

  /// `oggi`, `domani`, `tra 12 giorni`, `ieri`, `3 giorni fa`.
  static String relativeDays(int days) => switch (days) {
        0 => 'oggi',
        1 => 'domani',
        -1 => 'ieri',
        > 1 => 'tra $days giorni',
        _ => '${days.abs()} giorni fa',
      };

  /// Amount pre-filled in a text field: `1299,00` (no symbol, no grouping).
  static String moneyInput(int cents) => '${cents ~/ 100},${(cents % 100).toString().padLeft(2, '0')}';

  static final _thousandsOnly = RegExp(r'^\d{1,3}(\.\d{3})+$');

  /// Euro amount typed by the user → cents. Accepts `24,90`, `24.90`,
  /// `1.299,00` and, as Italians write it, `1.299` for one thousand.
  static int? parseMoneyInput(String text) {
    final cleaned = text.replaceAll('€', '').replaceAll(RegExp(r'\s'), '');
    if (cleaned.isEmpty) return null;
    String normalized;
    if (_thousandsOnly.hasMatch(cleaned)) {
      normalized = cleaned.replaceAll('.', '');
    } else if (cleaned.contains(',') && cleaned.contains('.')) {
      normalized = cleaned.lastIndexOf(',') > cleaned.lastIndexOf('.')
          ? cleaned.replaceAll('.', '').replaceAll(',', '.')
          : cleaned.replaceAll(',', '');
    } else {
      normalized = cleaned.replaceAll(',', '.');
    }
    final value = double.tryParse(normalized);
    if (value == null || !value.isFinite || value < 0) return null;
    return (value * 100).round();
  }
}
