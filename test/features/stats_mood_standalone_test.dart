import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/core/time/now_provider.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/features/journal/daily_note_providers.dart';
import 'package:nowpill/features/stats/stats_providers.dart';

void main() {
  test(
    'standalone mood on a day with no check-ins feeds the mood insight',
    () async {
      final db = AppDatabase.withExecutor(
        NativeDatabase.memory(),
        deviceId: 'devA',
      );
      addTearDown(db.close);
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          nowProvider.overrideWithValue(DateTime(2026, 12, 24, 12)),
        ],
      );
      addTearDown(container.dispose);

      await db.dailyNotesDao.upsert(
        date: formatDate(DateTime(2026, 12, 24)),
        mood: 5,
      );
      await container.read(dailyNotesSnapshotProvider.future);
      final insight = container.read(moodInsightProvider);
      expect(insight.days, 1);
      expect(insight.average, closeTo(5, 0.01));
    },
  );

  test('a standalone mood overrides a check-in mood on the same day', () async {
    final db = AppDatabase.withExecutor(
      NativeDatabase.memory(),
      deviceId: 'devA',
    );
    addTearDown(db.close);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        nowProvider.overrideWithValue(DateTime(2026, 12, 24, 12)),
      ],
    );
    addTearDown(container.dispose);

    const day = '2026-12-24';
    final habit = await container
        .read(habitRepositoryProvider)
        .create(name: 'Read', color: 1);
    await container.read(habitRepositoryProvider).checkIn(habit, day, mood: 2);
    await db.dailyNotesDao.upsert(date: day, mood: 5);

    // StreamProviders resolve on the next microtask; flush before reading
    // the synchronous insight provider.
    await container.read(dailyNotesSnapshotProvider.future);
    final insight = container.read(moodInsightProvider);
    expect(insight.days, 1);
    expect(insight.average, closeTo(5, 0.01));
  });
}
