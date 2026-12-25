import 'package:intl/intl.dart';

/// Local business-date helpers (`YYYY-MM-DD`) so late-night sales past
/// 18:00 UTC stay on the correct local fair day (e.g. Asia/Dhaka UTC+6).
class FairDates {
  static final DateFormat _isoDay = DateFormat('yyyy-MM-dd');
  static final DateFormat _prettyDay = DateFormat('EEE, d MMM yyyy');
  static final DateFormat _shortDay = DateFormat('d MMM');
  static final DateFormat _timeOnly = DateFormat('h:mm a');

  static String businessDate([DateTime? instant]) {
    final local = (instant ?? DateTime.now()).toLocal();
    return _isoDay.format(local);
  }

  static DateTime parseBusinessDate(String yyyyMmDd) {
    final parts = yyyyMmDd.split('-');
    if (parts.length != 3) return DateTime.now();
    return DateTime(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
  }

  static String formatPretty(String yyyyMmDd) {
    final today = businessDate();
    if (yyyyMmDd == today) {
      return 'Today · ${_shortDay.format(parseBusinessDate(yyyyMmDd))}';
    }
    return _prettyDay.format(parseBusinessDate(yyyyMmDd));
  }

  static String formatShort(String yyyyMmDd) =>
      _shortDay.format(parseBusinessDate(yyyyMmDd));

  static String formatTime(DateTime dt) => _timeOnly.format(dt.toLocal());

  static String shiftDay(String yyyyMmDd, int days) {
    final dt = parseBusinessDate(yyyyMmDd);
    return businessDate(DateTime(dt.year, dt.month, dt.day + days));
  }
}
