import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/core/settings/app_settings.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/notifications/notification_service.dart';
import 'package:nowpill/data/notifications/reminder_coordinator.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/reminder_planner.dart';
import 'package:nowpill/domain/vacation.dart' as vacation_domain;

import 'test_database.dart';

/// Records scheduling calls instead of touching a platform plugin.
class RecordingNotificationService extends NotificationService {
  RecordingNotificationService() : super();

  final List<(int id, DateTime when, String label)> scheduled = [];
  int cancelAllCalls = 0;
  bool noOp = false;

  @override
  bool get isNoOp => noOp;

  @override
  Future<void> cancelAll() async {
    cancelAllCalls++;
    scheduled.clear();
  }

  @override
  Future<void> scheduleAll(
    Iterable<ReminderOccurrence> occurrences, {
    required int Function(ReminderOccurrence, int) idFor,
  }) async {
    var slot = 0;
    for (final occ in occurrences) {
      scheduled.add((idFor(occ, slot), occ.when, occ.label));
      slot++;
    }
  }
}

void main() {
  late AppDatabase db;
  late RecordingNotificationService notifications;
  late ReminderCoordinator coordinator;

  // Fixed "now" so planned occurrences are deterministic: Mon 2026-11-23 08:00.
  final now = DateTime(2026, 11, 23, 8);

  setUp(() {
    db = createTestDatabase();
    notifications = RecordingNotificationService();
    coordinator = ReminderCoordinator(
      habits: HabitRepository(db),
      notifications: notifications,
      clock: () => now,
    );
  });

  tearDown(() async {
    await coordinator.dispose();
    await db.close();
  });

  test('schedules habit reminders at the reminder time', () async {
    final habits = HabitRepository(db);
    await habits.create(
      name: 'Meditate',
      color: 0xFF2DD4A8,
      reminderTime: DateTime(2026, 11, 23, 9),
    );

    await coordinator.rescheduleAll();

    expect(notifications.scheduled, hasLength(kHabitReminderHorizon));
    expect(notifications.scheduled.first.$3, 'Meditate');
    expect(notifications.scheduled.first.$2, DateTime(2026, 11, 23, 9));
    expect(notifications.scheduled.first.$1, habitReminderId(1, 0));
  });

  test('skips habits without a reminder and archived habits', () async {
    final habits = HabitRepository(db);
    await habits.create(name: 'NoReminder', color: 0xFF2DD4A8);
    final archived = await habits.create(
      name: 'Archived',
      color: 0xFF2DD4A8,
      reminderTime: DateTime(2026, 11, 23, 9),
    );
    await habits.archive(archived);

    await coordinator.rescheduleAll();
    expect(notifications.scheduled, isEmpty);
  });

  test('checked-in today is skipped', () async {
    final habits = HabitRepository(db);
    final id = await habits.create(
      name: 'Meditate',
      color: 0xFF2DD4A8,
      reminderTime: DateTime(2026, 11, 23, 9),
    );
    await habits.checkIn(id, formatDate(now));

    await coordinator.rescheduleAll();
    // Today is done, so the first scheduled occurrence is tomorrow.
    expect(notifications.scheduled.first.$2, DateTime(2026, 11, 24, 9));
  });

  test('vacation days get no habit reminders', () async {
    final habits = HabitRepository(db);
    await habits.create(
      name: 'Meditate',
      color: 0xFF2DD4A8,
      reminderTime: DateTime(2026, 11, 23, 9),
    );
    await habits.createVacation('2026-11-24', '2026-11-26');

    await coordinator.rescheduleAll();
    expect(notifications.scheduled.map((s) => s.$2.day), [
      23,
      27,
      28,
      29,
      30,
      1,
      2,
    ]);
  });

  test('skipped days get no habit reminders', () async {
    final habits = HabitRepository(db);
    final id = await habits.create(
      name: 'Meditate',
      color: 0xFF2DD4A8,
      reminderTime: DateTime(2026, 11, 23, 9),
    );
    await habits.skipHabitDay(id, '2026-11-23');
    await habits.skipHabitDay(id, '2026-11-24');

    await coordinator.rescheduleAll();
    expect(notifications.scheduled.map((s) => s.$2.day), [
      25,
      26,
      27,
      28,
      29,
      30,
      1,
    ]);
  });

  test('a scoped vacation only silences its targets', () async {
    final habits = HabitRepository(db);
    final gym = await habits.create(
      name: 'Gym',
      color: 0xFF2DD4A8,
      reminderTime: DateTime(2026, 11, 23, 9),
    );
    await habits.create(
      name: 'Read',
      color: 0xFFFFB454,
      reminderTime: DateTime(2026, 11, 23, 9),
    );
    await habits.createVacation('2026-11-24', '2026-11-26', allHabits: false);
    final period = (await habits.getAllVacationPeriods()).single;
    final gymRow = (await habits.getAll()).firstWhere((h) => h.id == gym);
    await habits.replaceVacationScopes(period.uuid, [
      vacation_domain.VacationScope(
        periodUuid: period.uuid,
        targetKind: VacationTargetKind.habit,
        targetUuid: gymRow.uuid,
      ),
    ]);

    await coordinator.rescheduleAll();
    final gymDays = notifications.scheduled
        .where((s) => s.$3 == 'Gym')
        .map((s) => s.$2.day)
        .toList();
    final readDays = notifications.scheduled
        .where((s) => s.$3 == 'Read')
        .map((s) => s.$2.day)
        .toList();
    expect(gymDays, [23, 27, 28, 29, 30, 1, 2]);
    expect(readDays.first, 23);
    expect(readDays, contains(24));
  });

  test('reschedule clears prior notifications first', () async {
    final habits = HabitRepository(db);
    await habits.create(
      name: 'Meditate',
      color: 0xFF2DD4A8,
      reminderTime: DateTime(2026, 11, 23, 9),
    );
    await coordinator.rescheduleAll();
    await coordinator.rescheduleAll();
    expect(notifications.cancelAllCalls, 2);
    expect(notifications.scheduled, hasLength(kHabitReminderHorizon));
  });

  test('web no-op schedules nothing', () async {
    notifications.noOp = true;
    final habits = HabitRepository(db);
    await habits.create(
      name: 'Meditate',
      color: 0xFF2DD4A8,
      reminderTime: DateTime(2026, 11, 23, 9),
    );
    await coordinator.rescheduleAll();
    expect(notifications.scheduled, isEmpty);
    expect(notifications.cancelAllCalls, 0);
  });

  group('briefing calendar arithmetic (DST-safe)', () {
    test('calendarDayOffset uses constructor arithmetic, not Duration', () {
      // Fall-back weekend in DST zones (2026-11-01 in the US): a 24h
      // Duration from midnight lands at 23:00 on the *same* calendar day.
      final next = calendarDayOffset(DateTime(2026, 10, 31, 15, 30), 1);
      expect((next.year, next.month, next.day), (2026, 11, 1));
      expect((next.hour, next.minute, next.second), (0, 0, 0));

      final horizon = calendarDayOffset(DateTime(2026, 11, 23, 8), 60);
      expect((horizon.year, horizon.month, horizon.day), (2027, 1, 22));

      final acrossYear = calendarDayOffset(DateTime(2026, 12, 31), 1);
      expect((acrossYear.year, acrossYear.month, acrossYear.day), (2027, 1, 1));
    });

    test(
      'briefings land on consecutive calendar days at the set time',
      () async {
        // Clock on the morning before the US fall-back transition; the seven
        // briefing days must be seven distinct calendar days.
        final briefingCoordinator = ReminderCoordinator(
          habits: HabitRepository(db),
          notifications: notifications,
          clock: () => DateTime(2026, 10, 31, 6),
          settings: () => const AppSettings(briefingMorningMinute: 7 * 60),
        );
        addTearDown(briefingCoordinator.dispose);
        await HabitRepository(db).create(name: 'Meditate', color: 0xFF2DD4A8);

        await briefingCoordinator.rescheduleAll();

        final briefings = notifications.scheduled
            .where((s) => s.$1 >= briefingReminderId(0, evening: false))
            .toList();
        expect(briefings, hasLength(kHabitReminderHorizon));
        final days = briefings.map((s) => (s.$2.year, s.$2.month, s.$2.day));
        expect(days, [
          (2026, 10, 31),
          (2026, 11, 1),
          (2026, 11, 2),
          (2026, 11, 3),
          (2026, 11, 4),
          (2026, 11, 5),
          (2026, 11, 6),
        ]);
        expect(
          briefings.every((s) => s.$2.hour == 7 && s.$2.minute == 0),
          isTrue,
        );
      },
    );
  });

  test(
    'started coordinator reacts to CRUD and check-ins via streams',
    () async {
      final habits = HabitRepository(db);
      coordinator.start();

      // Creating a habit with a reminder triggers a debounced reschedule.
      final id = await habits.create(
        name: 'Meditate',
        color: 0xFF2DD4A8,
        reminderTime: DateTime(2026, 11, 23, 9),
      );
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(notifications.scheduled, hasLength(kHabitReminderHorizon));
      expect(notifications.scheduled.first.$2, DateTime(2026, 11, 23, 9));

      // Checking in today rolls the first occurrence to tomorrow.
      await habits.checkIn(id, formatDate(now));
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(notifications.scheduled.first.$2, DateTime(2026, 11, 24, 9));

      // Archiving removes every reminder for the habit.
      await habits.archive(id);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(notifications.scheduled, isEmpty);
    },
  );

  test('started coordinator reacts to a skip via the skips stream', () async {
    final habits = HabitRepository(db);
    final id = await habits.create(
      name: 'Meditate',
      color: 0xFF2DD4A8,
      reminderTime: DateTime(2026, 11, 23, 9),
    );
    coordinator.start();
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(notifications.scheduled.first.$2, DateTime(2026, 11, 23, 9));

    // Skipping today (neutral, like paused) must silence today's reminder
    // without any direct rescheduleAll call.
    await habits.skipHabitDay(id, formatDate(now));
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(notifications.scheduled.first.$2, DateTime(2026, 11, 24, 9));
  });
}
