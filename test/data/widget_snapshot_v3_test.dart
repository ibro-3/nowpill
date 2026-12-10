import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/widget/widget_bridge_service.dart';
import 'package:nowpill/data/widget/widget_snapshot.dart';
import 'package:nowpill/data/widget/widget_snapshot_controller.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/features/today/today_view_model.dart';

import 'test_database.dart';

/// Records bridge pushes instead of touching a platform channel.
class RecordingBridge extends WidgetBridgeService {
  RecordingBridge() : super();

  final List<WidgetSnapshot> pushed = [];

  @override
  bool get supported => true;

  @override
  Future<bool> update(WidgetSnapshot snapshot) async {
    pushed.add(snapshot);
    return true;
  }
}

void main() {
  group('v3 widget data (score + heatmap)', () {
    test('buildWidgetSnapshot carries recent days and top score', () {
      final snap = buildWidgetSnapshot(
        vm: TodayViewModel.empty,
        streaksByHabitName: const {},
        dateKey: '2026-12-09',
        now: DateTime(2026, 12, 9, 8),
        recentDays: const [
          WidgetDay(dateKey: '2026-12-08', done: 1, total: 2),
          WidgetDay(dateKey: '2026-12-09', done: 0, total: 2),
        ],
        topScore: 64,
        topScoreHabitName: 'Run',
      );
      final json = snap.toJson();
      expect(json['topScore'], 64);
      expect(json['topScoreHabitName'], 'Run');
      final days = json['recentDays'] as List;
      expect(days, hasLength(2));
      expect((days[1] as Map)['date'], '2026-12-09');
      expect((days[1] as Map)['done'], 0);
      expect((days[1] as Map)['total'], 2);
    });
  });

  group('WidgetSnapshotController v3', () {
    late AppDatabase db;
    late RecordingBridge bridge;
    late WidgetSnapshotController controller;
    final now = DateTime(2026, 12, 9, 8);

    setUp(() {
      db = createTestDatabase();
      bridge = RecordingBridge();
      controller = WidgetSnapshotController(
        habits: HabitRepository(db),
        bridge: bridge,
        clock: () => now,
      );
    });

    tearDown(() async {
      await controller.dispose();
      await db.close();
    });

    test(
      'recent days span 35 days ending today with per-day progress',
      () async {
        final habits = HabitRepository(db);
        final id = await habits.create(name: 'Read', color: 0xFF2DD4A8);
        await habits.update(
          (await habits.getById(id))!.copyWith(
            createdAt: now.subtract(const Duration(days: 40)).toUtc(),
          ),
        );
        await habits.checkIn(
          id,
          formatDate(now.subtract(const Duration(days: 1))),
        );

        await controller.refresh();

        final snap = bridge.pushed.single;
        expect(snap.recentDays, hasLength(35));
        expect(snap.recentDays.last.dateKey, formatDate(now));
        expect(
          snap.recentDays.first.dateKey,
          formatDate(now.subtract(const Duration(days: 34))),
        );
        final yesterday = snap.recentDays[33];
        expect(yesterday.done, 1);
        expect(yesterday.total, 1);
        expect(snap.recentDays.last.done, 0);
      },
    );

    test('top score comes from the strongest habit', () async {
      final habits = HabitRepository(db);
      final id = await habits.create(name: 'Run', color: 0xFFFF6B5E);
      await habits.update(
        (await habits.getById(id))!.copyWith(
          createdAt: now.subtract(const Duration(days: 40)).toUtc(),
        ),
      );
      await habits.checkIn(id, formatDate(now));

      await controller.refresh();

      final snap = bridge.pushed.single;
      // One completion: 100 * 0.22 = 22.
      expect(snap.topScore, 22);
      expect(snap.topScoreHabitName, 'Run');
    });
  });
}
