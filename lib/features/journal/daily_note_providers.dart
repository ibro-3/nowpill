import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/app_database.dart';
import '../../data/repositories/daily_notes_repository.dart';

/// All standalone daily mood/journal entries ([DailyNote]), newest day first.
final dailyNotesProvider = StreamProvider<List<DailyNote>>((ref) {
  return ref.watch(dailyNotesRepositoryProvider).watchAll();
});

/// Snapshot of daily notes for synchronous derived providers (the mood
/// insight). Riverpod invalidates it whenever a daily note is inserted,
/// updated or deleted via the repository.
final dailyNotesSnapshotProvider = FutureProvider<List<DailyNote>>((ref) async {
  // Subscribe to the live stream so changes invalidate this snapshot.
  ref.watch(dailyNotesProvider);
  return ref.watch(dailyNotesRepositoryProvider).getAll();
});
