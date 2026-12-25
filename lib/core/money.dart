import 'package:intl/intl.dart';

/// Exact integer minor-unit (paisa) money helpers for Bangladeshi Taka (BDT ৳).
/// 1 BDT = 100 paisa. Avoids all IEEE floating-point rounding drift.
class MoneyFormat {
  static const String symbol = '৳';
  static const String currencyCode = 'BDT';

  static final NumberFormat _wholeFormatter = NumberFormat('#,##0', 'en_US');
  static final NumberFormat _decimalFormatter = NumberFormat('#,##0.00', 'en_US');

  /// Format paisa as BDT string, hiding `.00` for clean whole-taka readability.
  static String formatBdt(int paisa, {bool showPlus = false, bool forceDecimals = false}) {
    final isNeg = paisa < 0;
    final absPaisa = paisa.abs();
    final hasFraction = absPaisa % 100 != 0;
    final amount = absPaisa / 100.0;
    final numStr = (hasFraction || forceDecimals)
        ? _decimalFormatter.format(amount)
        : _wholeFormatter.format(amount.round());
    final sign = isNeg
        ? '-'
        : (showPlus && paisa > 0)
            ? '+'
            : '';
    return '$sign$symbol$numStr';
  }

  /// Plain numeric string for pre-filling text fields (`125` or `125.50`).
  static String toInputString(int paisa) {
    final abs = paisa.abs();
    final whole = abs ~/ 100;
    final frac = abs % 100;
    final prefix = paisa < 0 ? '-' : '';
    if (frac == 0) return '$prefix$whole';
    return '$prefix$whole.${frac.toString().padLeft(2, '0')}';
  }

  /// Parses user input like "120", "120.5", "৳1,250.75" into exact integer paisa.
  /// Returns null if invalid or negative (unless [allowNegative] is true).
  static int? parseToPaisa(String raw, {bool allowNegative = false}) {
    final cleaned = raw
        .trim()
        .replaceAll(symbol, '')
        .replaceAll(',', '')
        .replaceAll(' ', '');
    if (cleaned.isEmpty) return null;
    final match = RegExp(r'^(-)?(\d+)(?:\.(\d{1,2}))?$').firstMatch(cleaned);
    if (match == null) return null;
    final neg = match.group(1) != null;
    if (neg && !allowNegative) return null;
    final whole = int.tryParse(match.group(2) ?? '');
    if (whole == null) return null;
    final fracRaw = match.group(3) ?? '';
    final frac = fracRaw.isEmpty
        ? 0
        : fracRaw.length == 1
            ? (int.parse(fracRaw) * 10)
            : int.parse(fracRaw);
    final total = whole * 100 + frac;
    return neg ? -total : total;
  }

  /// Margin percentage given selling price and processing cost in paisa.
  static double marginPercent({required int sellingPricePaisa, required int costPaisa}) {
    if (sellingPricePaisa <= 0) return 0;
    return ((sellingPricePaisa - costPaisa) / sellingPricePaisa) * 100;
  }

  static String formatPercent(double value) {
    if (value == value.roundToDouble()) return '${value.round()}%';
    return '${value.toStringAsFixed(1)}%';
  }
}
