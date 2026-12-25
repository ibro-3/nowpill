/// Competitor export parsers for the Settings import flow. Pure Dart; no
/// Flutter or IO imports. Shapes pinned by the 2026-12-25 export-format
/// research (see docs/competitor-gap-audit-2026-12-23.md, P0-3).
///
/// * **Habitify CSV** — semicolon-delimited `Habit;Date;Total log;Unit;
///   Status;Habit ID`. The vendor does not publish the `Date` format, so
///   ISO dates and both slash orders are accepted (rule pinned in
///   [parseFlexibleDate]).
library;

import 'csv_table.dart';

/// Parses a Habitify CSV export into check-in rows.
///
/// Skips `Skipped`/`Failed` rows, unparseable dates and zero/unparseable
/// `Total log` values; an empty `Total log` means a full check-in (value 1).
/// Throws [FormatException] when the header lacks `Habit` + `Status`.
List<CsvImportRow> parseHabitifyCsv(String content) {
  final rows = parseCsv(
    content,
    delimiter: ';',
  ).where((row) => row.any((f) => f.trim().isNotEmpty)).toList();
  if (rows.isEmpty) throw const FormatException('Empty CSV document.');

  final header = [for (final f in rows.first) f.trim().toLowerCase()];
  if (!header.contains('habit') || !header.contains('status')) {
    throw const FormatException('Unrecognized Habitify CSV header.');
  }
  final habitIdx = header.indexOf('habit');
  final dateIdx = header.indexOf('date');
  final logIdx = header.indexOf('total log');
  final statusIdx = header.indexOf('status');

  String cell(List<String> row, int idx) =>
      idx >= 0 && idx < row.length ? row[idx].trim() : '';

  final result = <CsvImportRow>[];
  for (final row in rows.skip(1)) {
    if (cell(row, statusIdx).toLowerCase() != 'completed') continue;
    final name = cell(row, habitIdx);
    if (name.isEmpty) continue;
    final date = parseFlexibleDate(cell(row, dateIdx));
    if (date == null) continue;
    final rawLog = cell(row, logIdx);
    final double value;
    if (rawLog.isEmpty) {
      value = 1;
    } else {
      final parsed = double.tryParse(rawLog);
      if (parsed == null || parsed == 0) continue;
      value = parsed;
    }
    result.add(CsvImportRow(habitName: name, date: date, value: value));
  }
  return result;
}

/// Parses the date formats Habitify exports may use, returning `yyyy-MM-dd`
/// or null when unparseable.
///
/// Pinned rule: `first > 12` ⇒ dd/MM/yyyy; `second > 12` ⇒ MM/dd/yyyy;
/// both ≤ 12 ⇒ MM/dd/yyyy. ISO `yyyy-MM-dd` (with optional time) passes
/// through when it is a real calendar day.
String? parseFlexibleDate(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;

  final iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(text);
  if (iso != null) {
    return _calendarDay(
      int.parse(iso.group(1)!),
      int.parse(iso.group(2)!),
      int.parse(iso.group(3)!),
    );
  }

  final slash = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(text);
  if (slash == null) return null;
  final a = int.parse(slash.group(1)!);
  final b = int.parse(slash.group(2)!);
  final year = int.parse(slash.group(3)!);
  if (a > 12 && b <= 12) return _calendarDay(year, b, a);
  if (b > 12 && a <= 12) return _calendarDay(year, a, b);
  if (a <= 12 && b <= 12) return _calendarDay(year, a, b);
  return null;
}

/// `yyyy-MM-dd` when [year]/[month]/[day] form a real day, else null.
String? _calendarDay(int year, int month, int day) {
  final parsed = DateTime.tryParse(
    '$year-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}',
  );
  if (parsed == null) return null;
  if (parsed.year != year || parsed.month != month || parsed.day != day) {
    return null;
  }
  final key =
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
  return key;
}
