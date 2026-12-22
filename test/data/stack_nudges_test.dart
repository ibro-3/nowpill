import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/notifications/notification_service.dart';
import 'package:nowpill/data/notifications/stack_nudges.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_database.dart';

/// Reminder-triggered stacking (v0.70): one immediate nudge per stacked habit
/// per day, deduped through the ledger.
class _RecordingNotifications extends NotificationService {
  final List<(int id, String title, String body)> shown = [];

  /// What the platform reports for the next show; tests flip it to simulate
  /// a notification the OS refused.
  bool result = true;

  @override
  Future<bool> showNow({
    required int id,
    required String title,
    required String body,
  }) async {
    shown.add((id, title, body));
    return result;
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
  late HabitRepository habits;
  late _RecordingNotifications notifications;
  late _MemoryLedger ledger;

  // Fixed local "now": Mon 2026-11-23 08:00.
  final now = DateTime(2026, 11, 23, 8);
  final nine = DateTime(2026, 11, 23, 9);

  setUp(() {
    db = createTestDatabase();
    habits = HabitRepository(db);
    notifications = _RecordingNotifications();
    ledger = _MemoryLedger();
  });

  tearDown(() => db.close());

  Future<void> run(DateTime at) => runStackNudges(
    habits: habits,
    notifications: notifications,
    ledger: ledger,
    now: at,
  );

  Future<int> habit(
    String name, {
    DateTime? reminder,
    String? stackedAfterUuid,
    HabitKind kind = HabitKind.build,
  }) => habits.create(
    name: name,
    color: 1,
    reminderTime: reminder,
    stackedAfterUuid: stackedAfterUuid,
    kind: kind,
  );

  Future<(int anchor, int child)> pair({
    bool childReminder = true,
    HabitKind childKind = HabitKind.build,
  }) async {
    final anchor = await habit('Anchor', reminder: nine);
    final child = await habit(
      'Child',
      reminder: childReminder ? nine : null,
      stackedAfterUuid: (await habits.getById(anchor))!.uuid,
      kind: childKind,
    );
    return (anchor, child);
  }

  test('a checked anchor nudges its stacked child once', () async {
    final (anchor, child) = await pair();

    await habits.checkIn(anchor, formatDate(now));
    await run(now);

    expect(notifications.shown, hasLength(1));
    expect(notifications.shown.single.$1, stackNudgeNotificationId(child));
    expect(notifications.shown.single.$2, isNotEmpty);
    expect(notifications.shown.single.$3, contains('Anchor'));
    expect(notifications.shown.single.$3, contains('Child'));

    // Running again the same day (another reschedule) must not repeat it.
    await run(now);
    expect(notifications.shown, hasLength(1));
  });

  test('the next day nudges again', () async {
    final (anchor, _) = await pair();
    final tomorrow = now.add(const Duration(days: 1));

    await habits.checkIn(anchor, formatDate(now));
    await run(now);
    await habits.checkIn(anchor, formatDate(tomorrow));
    await run(tomorrow);

    expect(notifications.shown, hasLength(2));
  });

  test('a refused nudge is not marked and retries on the next run', () async {
    final (anchor, _) = await pair();
    await habits.checkIn(anchor, formatDate(now));

    notifications.result = false;
    await run(now);
    expect(notifications.shown, hasLength(1));

    // Not spent for the day: the next run tries again, then dedupes.
    notifications.result = true;
    await run(now);
    expect(notifications.shown, hasLength(2));

    await run(now);
    expect(notifications.shown, hasLength(2));
  });

  test('an unchecked anchor nudges nothing', () async {
    await pair();

    await run(now);

    expect(notifications.shown, isEmpty);
  });

  test('a child already checked today is not nudged', () async {
    final (anchor, child) = await pair();

    await habits.checkIn(anchor, formatDate(now));
    await habits.checkIn(child, formatDate(now));
    await run(now);

    expect(notifications.shown, isEmpty);
  });

  test('a paused child is not nudged', () async {
    final (anchor, _) = await pair();

    await habits.checkIn(anchor, formatDate(now));
    await habits.createVacation(formatDate(now), formatDate(now));
    await run(now);

    expect(notifications.shown, isEmpty);
  });

  test('an archived child is not nudged', () async {
    final (anchor, child) = await pair();

    await habits.checkIn(anchor, formatDate(now));
    await habits.archive(child);
    await run(now);

    expect(notifications.shown, isEmpty);
  });

  test('a child without a reminder is not nudged', () async {
    final (anchor, _) = await pair(childReminder: false);

    await habits.checkIn(anchor, formatDate(now));
    await run(now);

    expect(notifications.shown, isEmpty);
  });

  test('a quit child is not nudged', () async {
    final (anchor, _) = await pair(childKind: HabitKind.quit);

    await habits.checkIn(anchor, formatDate(now));
    await run(now);

    expect(notifications.shown, isEmpty);
  });

  test('an A↔B cycle nudges each habit at most once per day', () async {
    final a = await habit('A', reminder: nine);
    final b = await habit('B', reminder: nine);
    await habits.setStackedAfter(a, (await habits.getById(b))!.uuid);
    await habits.setStackedAfter(b, (await habits.getById(a))!.uuid);

    // Checking A makes B's anchor done: B is nudged, A is not.
    await habits.checkIn(a, formatDate(now));
    await run(now);
    expect(notifications.shown, hasLength(1));
    expect(notifications.shown.single.$1, stackNudgeNotificationId(b));

    await run(now);
    expect(notifications.shown, hasLength(1));

    // Next day the other direction can fire once.
    final tomorrow = now.add(const Duration(days: 1));
    await habits.checkIn(b, formatDate(tomorrow));
    await run(tomorrow);
    expect(notifications.shown, hasLength(2));
    expect(notifications.shown.last.$1, stackNudgeNotificationId(a));
  });

  test('PrefsNudgeLedger remembers one day per habit', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final prefsLedger = PrefsNudgeLedger(prefs);

    expect(prefsLedger.nudgedOn(7, '2026-11-23'), isFalse);
    await prefsLedger.markNudged(7, '2026-11-23');

    expect(prefsLedger.nudgedOn(7, '2026-11-23'), isTrue);
    expect(prefsLedger.nudgedOn(7, '2026-11-24'), isFalse);
    expect(prefsLedger.nudgedOn(8, '2026-11-23'), isFalse);
    expect(prefs.getString('stack_nudge.7'), '2026-11-23');
  });
}
