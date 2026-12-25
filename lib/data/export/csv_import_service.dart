import '../../domain/csv_table.dart';
import '../../domain/date_utils.dart';
import '../repositories/habit_repository.dart';

/// Outcome of a CSV import, for the Settings snackbar.
class CsvImportResult {
  const CsvImportResult({
    required this.habitsCreated,
    required this.habitsReused,
    required this.checkinsAdded,
    required this.rowsSkipped,
  });

  final int habitsCreated;
  final int habitsReused;
  final int checkinsAdded;
  final int rowsSkipped;
}

/// Imports NowPill-long-format or Loop-wide CSV check-ins: habits are found
/// or created by name, check-ins are added where missing. New habits are
/// created with their earliest imported date as the creation date, so the
/// imported history counts in streaks/scores (engines replay from creation).
///
/// Importing the same file twice is idempotent.
class CsvImportService {
  CsvImportService(this._repo);

  final HabitRepository _repo;

  /// Mirrors the editor's brand palette (data layer cannot import the
  /// feature-layer icon catalog).
  static const _palette = [
    0xFF2DD4A8,
    0xFFFF6B5E,
    0xFFFFB454,
    0xFF5B8DEF,
    0xFF9B6DFF,
    0xFFEF5DA8,
    0xFF4CB944,
    0xFF00B4D8,
  ];

  Future<CsvImportResult> importCsv(String content) =>
      importRows(parseHabitCsv(content));

  /// Imports already-parsed rows (any supported source format). Habits are
  /// found or created by name; check-ins are added where missing.
  Future<CsvImportResult> importRows(List<CsvImportRow> rows) async {
    final todayKey = formatDate(DateTime.now());

    bool isValidRow(CsvImportRow row) {
      if (!_isCalendarDate(row.date)) return false;
      if (row.date.compareTo(todayKey) > 0) return false; // future
      if (row.value == 0) return false;
      return true;
    }

    // Earliest valid date per new habit → creation date.
    final earliest = <String, String>{};
    for (final row in rows) {
      if (!isValidRow(row)) continue;
      final current = earliest[row.habitName];
      if (current == null || row.date.compareTo(current) < 0) {
        earliest[row.habitName] = row.date;
      }
    }

    final existing = await _repo.getAll();
    final byLowerName = {for (final h in existing) h.name.toLowerCase(): h.id};
    final idsByName = <String, int>{};
    var created = 0;
    var reused = 0;

    Future<int> habitIdFor(String name) async {
      final cached = idsByName[name];
      if (cached != null) return cached;
      final found = byLowerName[name.toLowerCase()];
      if (found != null) {
        reused++;
        idsByName[name] = found;
        return found;
      }
      final start = earliest[name];
      final id = await _repo.create(
        name: name,
        color: _palette[existing.length % _palette.length],
        createdAt: start == null ? null : parseDate(start).toUtc(),
      );
      created++;
      idsByName[name] = id;
      return id;
    }

    var added = 0;
    var skipped = 0;
    final knownDates = <int, Set<String>>{};
    Future<Set<String>> datesFor(int habitId) async {
      return knownDates.putIfAbsent(habitId, () => <String>{});
    }

    for (final row in rows) {
      if (!isValidRow(row)) {
        skipped++;
        continue;
      }
      final habitId = await habitIdFor(row.habitName);
      final known = await datesFor(habitId);
      if (known.isEmpty) {
        known.addAll((await _repo.getCheckins(habitId)).map((c) => c.date));
      }
      final alreadyThere = known.contains(row.date);
      await _repo.checkIn(
        habitId,
        row.date,
        amount: row.value,
        completedAt: row.completedAt,
        note: row.note,
      );
      if (alreadyThere) {
        skipped++;
      } else {
        added++;
        known.add(row.date);
      }
      if (row.mood != null) {
        await _repo.setCheckinMood(habitId, row.date, row.mood);
      }
    }

    return CsvImportResult(
      habitsCreated: created,
      habitsReused: reused,
      checkinsAdded: added,
      rowsSkipped: skipped,
    );
  }

  static bool _isCalendarDate(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return false;
    return formatDate(parsed) == value;
  }
}
