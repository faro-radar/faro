import 'package:faro/core/format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('money uses Italian grouping and decimals', () {
    expect(FaroFormat.money(0), '€ 0,00');
    expect(FaroFormat.money(2490), '€ 24,90');
    expect(FaroFormat.money(123456789), '€ 1.234.567,89');
    expect(FaroFormat.money(-6400), '-€ 64,00');
    expect(FaroFormat.moneyShort(54850), '€ 549');
    expect(FaroFormat.signedMoney(1500), '+€ 15,00');
  });

  test('typed amounts accept every common Italian spelling', () {
    expect(FaroFormat.parseMoneyInput('24,90'), 2490);
    expect(FaroFormat.parseMoneyInput('24.90'), 2490);
    expect(FaroFormat.parseMoneyInput('€ 24,9'), 2490);
    expect(FaroFormat.parseMoneyInput('1.299,00'), 129900);
    expect(FaroFormat.parseMoneyInput('1,299.00'), 129900);
    expect(FaroFormat.parseMoneyInput('1.299'), 129900, reason: 'a dot before three digits groups thousands');
    expect(FaroFormat.parseMoneyInput('12.500.000'), 1250000000);
    expect(FaroFormat.parseMoneyInput(''), isNull);
    expect(FaroFormat.parseMoneyInput('gratis'), isNull);
    expect(FaroFormat.parseMoneyInput('-5'), isNull);
    expect(FaroFormat.parseMoneyInput('NaN'), isNull);
    expect(FaroFormat.parseMoneyInput('Infinity'), isNull);
  });

  test('a pre-filled amount parses back to the same cents', () {
    for (final cents in [0, 5, 99, 100, 2490, 54800, 129900, 123456789]) {
      expect(FaroFormat.parseMoneyInput(FaroFormat.moneyInput(cents)), cents);
    }
  });

  test('dates and relative days', () {
    expect(FaroFormat.shortDate('2027-11-15'), '15 nov 2027');
    expect(FaroFormat.longDate('2027-08-18'), '18 agosto 2027');
    expect(FaroFormat.isoDate(DateTime(2026, 2, 3)), '2026-02-03');
    expect(FaroFormat.relativeDays(0), 'oggi');
    expect(FaroFormat.relativeDays(1), 'domani');
    expect(FaroFormat.relativeDays(-1), 'ieri');
    expect(FaroFormat.relativeDays(12), 'tra 12 giorni');
    expect(FaroFormat.relativeDays(-3), '3 giorni fa');
  });
}
