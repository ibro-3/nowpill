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

/// One Daylio journal day extracted from a CSV export.
class DaylioEntry {
  const DaylioEntry({
    required this.date,
    this.moodLabel,
    this.activities = const [],
    this.noteTitle,
    this.note,
    this.time,
  });

  /// Local calendar day `yyyy-MM-dd`.
  final String date;

  /// Mood label TEXT as exported (custom labels included); never a score.
  final String? moodLabel;

  /// Activities split on `" | "`.
  final List<String> activities;

  final String? noteTitle;
  final String? note;
  final String? time;
}

const _daylioMoodTable = <String, int>{
  'wonderful': 5,
  'ecstatic': 5,
  'excited': 5,
  'captivated': 5,
  'great': 5,
  'happy': 4,
  'good': 4,
  'ok': 3,
  'okay': 3,
  'fine': 3,
  'neutral': 3,
  'bad': 2,
  'low': 2,
  'meh': 2,
  'sad': 2,
  'tired': 2,
  'awful': 1,
  'terrible': 1,
  'angry': 1,
  'stress': 1,
};

/// Maps a Daylio mood label to the 1–5 scale. Known labels only,
/// case-insensitive; unknown or null labels yield null — the importer must
/// never fabricate a score for a custom mood name.
int? daylioMoodScore(String? label) {
  if (label == null) return null;
  return _daylioMoodTable[label.trim().toLowerCase()];
}

/// Parses a Daylio CSV export (current 8-column or legacy 6-column shape)
/// into journal entries. Throws [FormatException] on unknown headers.
List<DaylioEntry> parseDaylioCsv(String content) {
  final rows = parseCsv(content)
      .where((row) => row.any((f) => f.trim().isNotEmpty))
      .toList();
  if (rows.isEmpty) throw const FormatException('Empty CSV document.');

  final header = [for (final f in rows.first) f.trim().toLowerCase()];
  String cell(List<String> row, String name) {
    final idx = header.indexOf(name);
    return idx >= 0 && idx < row.length ? row[idx].trim() : '';
  }

  if (header.contains('full_date')) {
    final entries = <DaylioEntry>[];
    for (final row in rows.skip(1)) {
      final date = cell(row, 'full_date');
      if (!_isIsoDay(date)) continue;
      final mood = cell(row, 'mood');
      final activities = cell(row, 'activities');
      final noteTitle = cell(row, 'note_title');
      final note = cell(row, 'note');
      entries.add(
        DaylioEntry(
          date: date,
          moodLabel: mood.isEmpty ? null : mood,
          activities: _splitActivities(activities),
          noteTitle: noteTitle.isEmpty ? null : noteTitle,
          note: note.isEmpty ? null : note,
          time: cell(row, 'time'),
        ),
      );
    }
    return entries;
  }

  // Legacy shape: year,date,time,mood,activities,note ("Month day" dates).
  if (header.length >= 5 &&
      header.first == 'year' &&
      header.contains('mood') &&
      header.contains('activities')) {
    final entries = <DaylioEntry>[];
    for (final row in rows.skip(1)) {
      final year = int.tryParse(cell(row, 'year'));
      final date = _legacyDay(year, cell(row, 'date'));
      if (date == null) continue;
      final mood = cell(row, 'mood');
      final activities = cell(row, 'activities');
      final note = cell(row, 'note');
      entries.add(
        DaylioEntry(
          date: date,
          moodLabel: mood.isEmpty ? null : mood,
          activities: _splitActivities(activities),
          note: note.isEmpty ? null : note,
          time: cell(row, 'time'),
        ),
      );
    }
    return entries;
  }

  throw const FormatException('Unrecognized Daylio CSV header.');
}

List<String> _splitActivities(String joined) => joined.isEmpty
    ? const []
    : [
        for (final a in joined.split('|'))
          if (a.trim().isNotEmpty) a.trim(),
      ];

bool _isIsoDay(String value) =>
    RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value) &&
    parseFlexibleDate(value) == value;

/// Builds `yyyy-MM-dd` from a legacy year + "Month day" text, or null.
String? _legacyDay(int? year, String monthDay) {
  if (year == null) return null;
  final match = RegExp(r'^([A-Za-z]+)\s+(\d{1,2})$')
      .firstMatch(monthDay.trim());
  if (match == null) return null;
  const months = <String, int>{
    'january': 1,
    'february': 2,
    'march': 3,
    'april': 4,
    'may': 5,
    'june': 6,
    'july': 7,
    'august': 8,
    'september': 9,
    'october': 10,
    'november': 11,
    'december': 12,
  };
  final month = months[match.group(1)!.toLowerCase()];
  if (month == null) return null;
  return _calendarDay(year, month, int.parse(match.group(2)!));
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
