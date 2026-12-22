import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/notifications/notification_service.dart';
import 'package:nowpill/data/notifications/reminder_coordinator.dart';
import 'package:nowpill/data/notifications/stack_nudges.dart';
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
  final List<(int id, String title, String body)> shownNow = [];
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

  @override
  Future<bool> showNow({
    required int id,
    required String title,
    required String body,
  }) async {
    shownNow.add((id, title, body));
    return true;
  }
}

class _MemoryLedger implements NudgeLedger {
  final Map<int, String> _days = {};

  @override
  bool nudgedOn(int habitId, String dayKey) => _days[habitId] == dayKey;

  @override
  Future<void> markNudged(int habitId, String dayKey) async {
    _days[habitId] = dayKey;
  }
}

void main() {
  late AppDatabase db;
  late RecordingNotificationService notifications;
  late _MemoryLedger ledger;
  late ReminderCoordinator coordinator;

  // Fixed "now" so planned occurrences are deterministic: Mon 2026-11-23 08:00.
  final now = DateTime(2026, 11, 23, 8);

  setUp(() {
    db = createTestDatabase();
    notifications = RecordingNotificationService();
    ledger = _MemoryLedger();
    coordinator = ReminderCoordinator(
      habits: HabitRepository(db),
      notifications: notifications,
      clock: () => now,
      ledgerResolver: () async => ledger,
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

  test('a stacked habit skips today once its anchor is checked', () async {
    final habits = HabitRepository(db);
    final anchorId = await habits.create(
      name: 'Anchor',
      color: 0xFF2DD4A8,
      reminderTime: DateTime(2026, 11, 23, 9),
    );
    final anchor = (await habits.getById(anchorId))!;
    await habits.create(
      name: 'Child',
      color: 0xFFFFB454,
      reminderTime: DateTime(2026, 11, 23, 9),
      stackedAfterUuid: anchor.uuid,
    );

    // Anchor unchecked: the child keeps its clock reminder for today.
    await coordinator.rescheduleAll();
    expect(
      notifications.scheduled.where((s) => s.$3 == 'Child').first.$2,
      DateTime(2026, 11, 23, 9),
    );

    // Anchor done: today's clock reminder is suppressed, tomorrow stays.
    await habits.checkIn(anchorId, formatDate(now));
    await coordinator.rescheduleAll();
    final childSlots = notifications.scheduled
        .where((s) => s.$3 == 'Child')
        .toList();
    expect(childSlots, hasLength(kHabitReminderHorizon));
    expect(childSlots.first.$2, DateTime(2026, 11, 24, 9));
  });

  test(
    'a stacked habit is nudged immediately once its anchor is done',
    () async {
      final habits = HabitRepository(db);
      final anchorId = await habits.create(
        name: 'Anchor',
        color: 0xFF2DD4A8,
        reminderTime: DateTime(2026, 11, 23, 9),
      );
      final anchor = (await habits.getById(anchorId))!;
      final childId = await habits.create(
        name: 'Child',
        color: 0xFFFFB454,
        reminderTime: DateTime(2026, 11, 23, 9),
        stackedAfterUuid: anchor.uuid,
      );
      await habits.checkIn(anchorId, formatDate(now));

      await coordinator.rescheduleAll();

      expect(notifications.shownNow, hasLength(1));
      expect(
        notifications.shownNow.single.$1,
        stackNudgeNotificationId(childId),
      );
      expect(notifications.shownNow.single.$3, contains('Anchor'));
      expect(notifications.shownNow.single.$3, contains('Child'));
    },
  );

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
}
