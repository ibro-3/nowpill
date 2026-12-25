import '../../domain/habit_importers.dart';
import '../repositories/daily_notes_repository.dart';

/// Outcome of a Daylio import, for the Settings snackbar.
class DaylioImportResult {
  const DaylioImportResult({
    required this.entriesImported,
    required this.moodsMapped,
  });

  /// Distinct dates whose content actually changed (no-ops are not counted).
  final int entriesImported;

  /// Rows whose mood label mapped to a 1–5 score.
  final int moodsMapped;
}

/// Imports Daylio CSV journal days into the v17 `daily_notes` table.
///
/// Daylio rows are journal days, not habit check-ins: each date becomes one
/// daily note. Same-date rows merge (mood kept unless the new row has one;
/// text appended line-by-line without duplicates). Unknown mood labels never
/// fabricate a score — the label text is preserved in the note instead.
class DaylioImportService {
  DaylioImportService(this._notes);

  final DailyNotesRepository _notes;

  Future<DaylioImportResult> importDaylio(String content) async {
    final entries = parseDaylioCsv(content);
    final dates = <String>{};
    var moodsMapped = 0;

    for (final entry in entries) {
      final existing = await _notes.forDate(entry.date);
      final score = daylioMoodScore(entry.moodLabel);
      if (score != null) moodsMapped++;

      final text = _entryText(entry);
      final mood = score ?? existing?.mood;
      // Duplicate lines must preserve the existing note: the DAO upsert is a
      // full replace, so writing null here would wipe stored journal text.
      String? note;
      if (text != null && existing?.note != null) {
        final lines = (existing!.note!).split('\n').toSet();
        note = lines.contains(text) ? existing.note : '${existing.note}\n$text';
      } else {
        note = text ?? existing?.note;
      }
      // Skip no-op writes: re-importing must not churn `updatedAt` (phantom
      // sync edits) or report dates that gained nothing.
      if (mood == existing?.mood && note == existing?.note) continue;
      if (mood == null && note == null) continue;

      await _notes.upsert(date: entry.date, mood: mood, note: note);
      dates.add(entry.date);
    }

    return DaylioImportResult(
      entriesImported: dates.length,
      moodsMapped: moodsMapped,
    );
  }

  /// Pinned composition: activities, then note title, then note body,
  /// joined by ` — `; null when every part is empty.
  String? _entryText(DaylioEntry entry) {
    final parts = <String>[
      if (entry.activities.isNotEmpty) entry.activities.join(' | '),
      if (entry.noteTitle != null) entry.noteTitle!,
      if (entry.note != null) entry.note!,
    ];
    if (parts.isEmpty) return null;
    final joined = parts.join(' — ');
    // Preserve an unmapped custom mood label as text.
    if (entry.moodLabel != null && daylioMoodScore(entry.moodLabel) == null) {
      return '${entry.moodLabel}: $joined';
    }
    return joined;
  }
}
