/// Month handling. Expense dates are stored as plain "YYYY-MM-DD" local
/// calendar days, never as UTC timestamps, so an expense added at 11pm IST
/// stays on the day the roommate actually bought the thing.
library;

import 'package:intl/intl.dart';

const String allTime = 'all';

String _pad(int n) => n.toString().padLeft(2, '0');

/// Today as a local "YYYY-MM-DD".
String todayISO([DateTime? now]) {
  final d = now ?? DateTime.now();
  return '${d.year.toString().padLeft(4, '0')}-${_pad(d.month)}-${_pad(d.day)}';
}

/// The current local month as "YYYY-MM".
String currentMonthKey([DateTime? now]) {
  final d = now ?? DateTime.now();
  return '${d.year.toString().padLeft(4, '0')}-${_pad(d.month)}';
}

/// "2026-10-16" -> "2026-10"
String monthKeyOf(String dateISO) =>
    dateISO.length >= 7 ? dateISO.substring(0, 7) : dateISO;

final RegExp _isoDay = RegExp(r'^\d{4}-\d{2}-\d{2}$');

bool isValidDateISO(String value) {
  if (!_isoDay.hasMatch(value)) return false;
  final parts = value.split('-').map(int.parse).toList();
  final y = parts[0], m = parts[1], d = parts[2];
  if (m < 1 || m > 12 || d < 1 || d > 31) return false;
  final probe = DateTime(y, m, d);
  return probe.year == y && probe.month == m && probe.day == d;
}

/// Parses a user-entered calendar date in DD/MM/YYYY form into the stored ISO
/// calendar-day format. Invalid dates (including impossible calendar days)
/// return null.
String? parseDateInput(String value) {
  final match = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(value.trim());
  if (match == null) return null;
  final iso = '${match[3]}-${match[2]}-${match[1]}';
  return isValidDateISO(iso) ? iso : null;
}

String formatDateInput(String dateISO) {
  if (!isValidDateISO(dateISO)) return '';
  final parts = dateISO.split('-');
  return '${parts[2]}/${parts[1]}/${parts[0]}';
}

/// "YYYY-MM-DD" -> local DateTime at midnight. Assumes a valid date.
DateTime parseISO(String dateISO) {
  final parts = dateISO.split('-').map(int.parse).toList();
  return DateTime(parts[0], parts[1], parts[2]);
}

/// "2026-10" -> "October 2026"
String formatMonthKey(String key) {
  if (key == allTime) return 'All time';
  final parts = key.split('-');
  if (parts.length < 2) return key;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (y == null || m == null || y == 0 || m == 0) return key;
  return DateFormat('MMMM yyyy', 'en_IN').format(DateTime(y, m, 1));
}

/// "2026-10-16" -> "16 Oct 2026"
String formatDateISO(String dateISO) {
  if (!isValidDateISO(dateISO)) return dateISO;
  return DateFormat('d MMM yyyy', 'en_IN').format(parseISO(dateISO));
}

/// Every month that has expenses, newest first, always including the current
/// month so a fresh household still has something to select.
List<String> monthsWithData(Iterable<String> dates, [DateTime? now]) {
  final keys = <String>{currentMonthKey(now)};
  for (final d in dates) {
    if (d.isNotEmpty) keys.add(monthKeyOf(d));
  }
  final list = keys.toList()..sort((a, b) => b.compareTo(a));
  return list;
}

bool matchesMonth(String dateISO, String filter) =>
    filter == allTime || monthKeyOf(dateISO) == filter;

class DateRange {
  const DateRange(this.startISO, this.endISO);
  final String startISO;
  final String endISO;
}

/// The first and last calendar day of "YYYY-MM". Day 0 of the *next* month is
/// the last day of this one, which gets February right without a leap rule.
DateRange monthRange(String key) {
  final parts = key.split('-').map(int.parse).toList();
  final lastDay = DateTime(parts[0], parts[1] + 1, 0).day;
  return DateRange('$key-01', '$key-${_pad(lastDay)}');
}

/// The month before/after `key`, as "YYYY-MM".
String shiftMonth(String key, int delta) {
  final parts = key.split('-').map(int.parse).toList();
  final probe = DateTime(parts[0], parts[1] + delta, 1);
  return '${probe.year.toString().padLeft(4, '0')}-${_pad(probe.month)}';
}
