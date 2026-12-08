/// Pure calendar-day helpers. All domain engines operate on local calendar
/// days represented as `yyyy-MM-dd` strings (timezone-proof) or date-only
/// [DateTime]s (time components ignored).
///
/// No Flutter imports — this is testable Dart.
library;

/// Strips the time components, returning local midnight for [day].
DateTime dateOnly(DateTime day) => DateTime(day.year, day.month, day.day);

/// Formats a [DateTime] as a local calendar day `yyyy-MM-dd`.
String formatDate(DateTime day) {
  final y = day.year.toString().padLeft(4, '0');
  final m = day.month.toString().padLeft(2, '0');
  final d = day.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// Parses a `yyyy-MM-dd` string into a date-only local [DateTime].
///
/// Throws [FormatException] if the string is not a valid calendar day.
DateTime parseDate(String date) {
  final parts = date.split('-');
  if (parts.length != 3) {
    throw FormatException('Expected yyyy-MM-dd', date);
  }
  final year = int.parse(parts[0]);
  final month = int.parse(parts[1]);
  final day = int.parse(parts[2]);
  final result = DateTime(year, month, day);
  // Reject overflow (e.g. 2026-02-30 silently becoming March).
  if (result.year != year || result.month != month || result.day != day) {
    throw FormatException('Invalid calendar day', date);
  }
  return result;
}

/// Returns the calendar day after [day].
DateTime nextDay(DateTime day) => DateTime(day.year, day.month, day.day + 1);

/// Returns the calendar day before [day].
DateTime previousDay(DateTime day) =>
    DateTime(day.year, day.month, day.day - 1);

/// Returns the calendar day [offset] days after [day] (negative = before),
/// at local midnight, via constructor arithmetic. Unlike
/// `day.add(Duration(days: offset))`, this cannot land on the previous/next
/// calendar day across a DST transition (23/25-hour days): the result's
/// year/month/day are always exactly [offset] calendar days later.
DateTime calendarDayOffset(DateTime day, int offset) =>
    DateTime(day.year, day.month, day.day + offset);

/// Whole days from [a] to [b] (positive when [b] is later). Time ignored.
///
/// Uses UTC date-only arithmetic so local DST transitions (23/25-hour days)
/// cannot truncate the result the way `Duration.inDays` would.
int daysBetween(DateTime a, DateTime b) {
  final da = DateTime.utc(a.year, a.month, a.day);
  final db = DateTime.utc(b.year, b.month, b.day);
  return db.difference(da).inDays;
}

/// The first day of the week containing [day].
///
/// Defaults to Monday (ISO) so domain engines keep their stable week
/// boundaries. Calendar views pass their locale-resolved [firstWeekday].
DateTime startOfWeek(DateTime day, {int firstWeekday = DateTime.monday}) {
  final d = DateTime(day.year, day.month, day.day);
  final offset = (d.weekday - firstWeekday + 7) % 7;
  return d.subtract(Duration(days: offset));
}

/// Number of days in the given [year]/[month].
int daysInMonth(int year, int month) {
  // Day 0 of the next month is the last day of this month.
  return DateTime(year, month + 1, 0).day;
}
