import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../db/app_database.dart';
import 'providers.dart';

part 'daily_notes_repository.g.dart';

/// Repository for standalone daily mood and journal entries.
class DailyNotesRepository {
  DailyNotesRepository(this._db);

  final AppDatabase _db;

  Stream<List<DailyNote>> watchAll() => _db.dailyNotesDao.watchAll();

  Future<List<DailyNote>> getAll() => _db.select(_db.dailyNotes).get();

  Future<DailyNote?> forDate(String date) => _db.dailyNotesDao.forDate(date);

  Future<void> upsert({required String date, int? mood, String? note}) =>
      _db.dailyNotesDao.upsert(date: date, mood: mood, note: note);

  Future<void> delete(String date) => _db.dailyNotesDao.deleteForDate(date);
}

@Riverpod(keepAlive: true)
DailyNotesRepository dailyNotesRepository(Ref ref) =>
    DailyNotesRepository(ref.watch(appDatabaseProvider));
