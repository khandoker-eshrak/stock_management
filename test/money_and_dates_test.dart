import 'package:flutter_test/flutter_test.dart';
import 'package:paprys_kitchen/core/dates.dart';
import 'package:paprys_kitchen/core/money.dart';

void main() {
  group('MoneyFormat (BDT ৳ integer paisa)', () {
    test('formats whole and fractional taka accurately', () {
      expect(MoneyFormat.formatBdt(0), '৳0');
      expect(MoneyFormat.formatBdt(125000), '৳1,250');
      expect(MoneyFormat.formatBdt(125050), '৳1,250.50');
      expect(MoneyFormat.formatBdt(-45000), '-৳450');
      expect(MoneyFormat.formatBdt(7500, showPlus: true), '+৳75');
    });

    test('parses user input without float rounding errors', () {
      expect(MoneyFormat.parseToPaisa('120'), 12000);
      expect(MoneyFormat.parseToPaisa('120.5'), 12050);
      expect(MoneyFormat.parseToPaisa('৳1,250.75'), 125075);
      expect(MoneyFormat.parseToPaisa('0.01'), 1);
      expect(MoneyFormat.parseToPaisa('-10'), isNull);
      expect(MoneyFormat.parseToPaisa('abc'), isNull);
      expect(MoneyFormat.parseToPaisa(''), isNull);
    });

    test('round-trips input strings cleanly', () {
      expect(MoneyFormat.toInputString(15000), '150');
      expect(MoneyFormat.toInputString(15050), '150.50');
      expect(MoneyFormat.toInputString(15005), '150.05');
    });

    test('calculates margin percentage safely', () {
      expect(
        MoneyFormat.marginPercent(sellingPricePaisa: 16000, costPaisa: 8000),
        50,
      );
      expect(
        MoneyFormat.marginPercent(sellingPricePaisa: 0, costPaisa: 8000),
        0,
      );
    });
  });

  group('FairDates (local business date)', () {
    test('shifts days correctly across month boundaries', () {
      expect(FairDates.shiftDay('2026-12-31', 1), '2027-01-01');
      expect(FairDates.shiftDay('2026-03-01', -1), '2026-02-28');
    });
  });
}
