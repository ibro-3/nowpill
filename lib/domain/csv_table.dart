/// Minimal RFC-4180-style CSV parsing/escaping plus habit-check-in import
/// row extraction. Two shapes are understood:
///
/// * **NowPill long format** (our own export): a header row with `habit` and
///   `date` columns (`habit,date,value,mood,completed_at[,note]`), one row
///   per check-in.
/// * **Loop wide format** (Loop Habit Tracker's extracted `Checkmarks.csv`):
///   header `Date,<habit names…>`, cells `YES_MANUAL`/`YES_AUTO` (done),
///   `NO`/`UNKNOWN`/empty (not done), or a numeric measurable value.
///
/// Pure Dart; no I/O.
library;

/// Parses CSV text into rows of fields. Handles quoted fields (delimiters,
/// newlines, `""` escapes), CRLF/LF endings, a leading BOM, and skips
/// blank lines. [delimiter] defaults to `,`; Habitify exports use `;`.
List<List<String>> parseCsv(String input, {String delimiter = ','}) {
  final rows = <List<String>>[];
  var field = StringBuffer();
  final current = <String>[];
  var inQuotes = false;
  var fieldStarted = false;

  void endField() {
    current.add(field.toString());
    field = StringBuffer();
    fieldStarted = false;
  }

  void endRow() {
    endField();
    if (!(current.length == 1 && current.first.isEmpty)) {
      rows.add(List.of(current));
    }
    current.clear();
  }

  var text = input;
  if (text.startsWith('\uFEFF')) text = text.substring(1);

  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        field.write(ch);
      }
      continue;
    }
    if (ch == '"' && !fieldStarted && field.isEmpty) {
      inQuotes = true;
      fieldStarted = true;
    } else if (ch == delimiter) {
      endField();
    } else if (ch == '\n') {
      endRow();
    } else if (ch == '\r') {
      // CRLF line endings: the \n that follows ends the row.
      continue;
    } else {
      field.write(ch);
      fieldStarted = true;
    }
  }
  if (fieldStarted || field.isNotEmpty || current.isNotEmpty) {
    endRow();
  }
  return rows;
}

/// Escapes one CSV field per RFC 4180 (quotes when the value contains a
/// comma, quote, or newline).
String csvEscapeField(String value) {
  if (!value.contains(',') &&
      !value.contains('"') &&
      !value.contains('\n') &&
      !value.contains('\r')) {
    return value;
  }
  return '"${value.replaceAll('"', '""')}"';
}

/// One habit check-in extracted from a CSV document.
class CsvImportRow {
  const CsvImportRow({
    required this.habitName,
    required this.date,
    this.value,
    this.mood,
    this.completedAt,
    this.note,
  });

  final String habitName;

  /// Local calendar day `yyyy-MM-dd` (format validated by the importer).
  final String date;

  /// Logged amount, or null for a classic full check-in.
  final double? value;

  final int? mood;
  final DateTime? completedAt;
  final String? note;
}

/// Extracts check-in rows from [content] in either supported shape.
/// Throws [FormatException] when the header matches neither shape.
List<CsvImportRow> parseHabitCsv(String content) {
  final all = parseCsv(content)
      .where((row) => row.any((f) => f.trim().isNotEmpty))
      .toList();
  if (all.isEmpty) throw const FormatException('Empty CSV document.');

  final header = [for (final f in all.first) f.trim()];
  final lower = [for (final f in header) f.toLowerCase()];

  // NowPill long format.
  final habitIdx = lower.indexOf('habit');
  final dateIdx = lower.indexOf('date');
  if (habitIdx >= 0 && dateIdx >= 0) {
    final valueIdx = lower.indexOf('value');
    final moodIdx = lower.indexOf('mood');
    final completedIdx = lower.indexOf('completed_at');
    final noteIdx = lower.indexOf('note');
    String cell(List<String> row, int idx) =>
        idx >= 0 && idx < row.length ? row[idx] : '';
    final rows = <CsvImportRow>[];
    for (final row in all.skip(1)) {
      final name = cell(row, habitIdx).trim();
      final date = cell(row, dateIdx).trim();
      if (name.isEmpty || date.isEmpty) continue;
      final rawValue = cell(row, valueIdx).trim();
      final rawMood = cell(row, moodIdx).trim();
      final rawCompleted = cell(row, completedIdx).trim();
      final note = cell(row, noteIdx).trim();
      rows.add(
        CsvImportRow(
          habitName: name,
          date: date,
          value: rawValue.isEmpty ? null : double.tryParse(rawValue),
          mood: rawMood.isEmpty ? null : int.tryParse(rawMood),
          completedAt: rawCompleted.isEmpty
              ? null
              : DateTime.tryParse(rawCompleted),
          note: note.isEmpty ? null : note,
        ),
      );
    }
    return rows;
  }

  // Loop wide format: Date,<habit names…>
  if (lower.first == 'date' && header.length > 1) {
    final rows = <CsvImportRow>[];
    for (final row in all.skip(1)) {
      if (row.isEmpty) continue;
      final date = row[0].trim();
      if (date.isEmpty) continue;
      for (var col = 1; col < header.length && col < row.length; col++) {
        final name = header[col].trim();
        if (name.isEmpty) continue;
        final cellValue = row[col].trim();
        if (cellValue.isEmpty) continue;
        final upper = cellValue.toUpperCase();
        if (upper.startsWith('YES') || upper == 'TRUE') {
          rows.add(CsvImportRow(habitName: name, date: date));
        } else if (upper == 'NO' || upper == 'UNKNOWN') {
          continue;
        } else {
          final numeric = double.tryParse(cellValue);
          if (numeric == null || numeric == 0) continue;
          rows.add(CsvImportRow(habitName: name, date: date, value: numeric));
        }
      }
    }
    return rows;
  }

  throw const FormatException('Unrecognized CSV header.');
}
