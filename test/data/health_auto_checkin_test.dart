import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';
import 'package:nowpill/core/platform/health_service.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/health/health_auto_checkin_service.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';

import 'test_database.dart';

class FakeHealth implements HealthService {
  FakeHealth({
    this.supported = true,
    this.granted = true,
    this.values = const {},
  });

  bool supported;
  bool granted;
  Map<HealthMetric, double?> values;
  int permissionRequests = 0;

  @override
  Future<bool> get isSupported async => supported;

  @override
  Future<bool> hasReadAccess() async => granted;

  @override
  Future<bool> requestReadAccess() async {
    permissionRequests++;
    return granted;
  }

  @override
  Future<double?> readToday(HealthMetric metric) async => values[metric];
}

void main() {
  late AppDatabase db;
  late HabitRepository habits;
  late FakeHealth health;

  setUp(() {
    db = createTestDatabase();
    habits = HabitRepository(db);
    health = FakeHealth();
  });

  tearDown(() async => db.close());

  HealthAutoCheckinService service() =>
      HealthAutoCheckinService(habits: habits, health: health);

  final today = formatDate(DateTime.now());

  test('checks in a steps habit that reached its target', () async {
    final id = await habits.create(
      name: 'Walk',
      color: 0xFF2DD4A8,
      targetAmount: 1000,
      healthMetric: HealthMetric.steps,
    );
    health.values = {HealthMetric.steps: 1500};

    await service().run();

    final rows = await habits.getCheckins(id);
    expect(rows.single.date, today);
    expect(rows.single.amount, 1500);
  });

  test('does not check in below the target', () async {
    final id = await habits.create(
      name: 'Walk',
      color: 0xFF2DD4A8,
      targetAmount: 1000,
      healthMetric: HealthMetric.steps,
    );
    health.values = {HealthMetric.steps: 999};

    await service().run();

    expect(await habits.getCheckins(id), isEmpty);
  });

  test('unsupported platform does nothing and asks nothing', () async {
    await habits.create(
      name: 'Walk',
      color: 0xFF2DD4A8,
      targetAmount: 1000,
      healthMetric: HealthMetric.steps,
    );
    health
      ..supported = false
      ..values = {HealthMetric.steps: 1500};

    await service().run();

    expect(health.permissionRequests, 0);
    expect(await habits.getAllCheckins(), isEmpty);
  });

  test('denied permission stops the run', () async {
    final id = await habits.create(
      name: 'Walk',
      color: 0xFF2DD4A8,
      targetAmount: 1000,
      healthMetric: HealthMetric.steps,
    );
    health
      ..granted = false
      ..values = {HealthMetric.steps: 1500};

    await service().run();

    expect(health.permissionRequests, 1);
    expect(await habits.getCheckins(id), isEmpty);
  });

  test('second run is idempotent', () async {
    final id = await habits.create(
      name: 'Walk',
      color: 0xFF2DD4A8,
      targetAmount: 1000,
      healthMetric: HealthMetric.steps,
    );
    health.values = {HealthMetric.steps: 1500};

    await service().run();
    await service().run();

    expect(await habits.getCheckins(id), hasLength(1));
  });

  test('habits without a health metric are ignored', () async {
    final id = await habits.create(
      name: 'Read',
      color: 0xFF5B8DEF,
      targetAmount: 10,
    );
    health.values = {HealthMetric.steps: 1500};

    await service().run();

    expect(await habits.getCheckins(id), isEmpty);
    expect(health.permissionRequests, 0);
  });

  test('checks in a sleep habit from hours of sleep', () async {
    final id = await habits.create(
      name: 'Sleep',
      color: 0xFF2DD4A8,
      targetAmount: 7,
      healthMetric: HealthMetric.sleep,
    );
    health.values = {HealthMetric.sleep: 7.5};

    await service().run();

    final rows = await habits.getCheckins(id);
    expect(rows.single.date, today);
    expect(rows.single.amount, 7.5);
  });

  test('checks in a workout habit from workout minutes', () async {
    final id = await habits.create(
      name: 'Workout',
      color: 0xFF2DD4A8,
      targetAmount: 30,
      healthMetric: HealthMetric.workoutMinutes,
    );
    health.values = {HealthMetric.workoutMinutes: 45};

    await service().run();

    final rows = await habits.getCheckins(id);
    expect(rows.single.date, today);
    expect(rows.single.amount, 45);
  });

  test('checks in a distance habit from kilometres', () async {
    final id = await habits.create(
      name: 'Run',
      color: 0xFF2DD4A8,
      targetAmount: 5,
      healthMetric: HealthMetric.distance,
    );
    health.values = {HealthMetric.distance: 6.2};

    await service().run();

    final rows = await habits.getCheckins(id);
    expect(rows.single.date, today);
    expect(rows.single.amount, 6.2);
  });

  test('normalizeHealthValue converts raw plugin totals to display units', () {
    // Sleep and workout durations arrive in milliseconds.
    expect(normalizeHealthValue(HealthMetric.sleep, 7.5 * 3600 * 1000), 7.5);
    expect(
      normalizeHealthValue(HealthMetric.workoutMinutes, 45 * 60 * 1000),
      45,
    );
    // Distance arrives in metres.
    expect(normalizeHealthValue(HealthMetric.distance, 6200), 6.2);
    // Steps and active calories need no conversion.
    expect(normalizeHealthValue(HealthMetric.steps, 1500), 1500);
    expect(normalizeHealthValue(HealthMetric.activeCalories, 320), 320);
  });

  test('healthTypeFor maps each metric to its plugin data type', () {
    expect(healthTypeFor(HealthMetric.steps), HealthDataType.STEPS);
    expect(
      healthTypeFor(HealthMetric.activeCalories),
      HealthDataType.ACTIVE_ENERGY_BURNED,
    );
    expect(healthTypeFor(HealthMetric.sleep), HealthDataType.SLEEP_ASLEEP);
    expect(healthTypeFor(HealthMetric.workoutMinutes), HealthDataType.WORKOUT);
    expect(healthTypeFor(HealthMetric.distance), HealthDataType.DISTANCE_DELTA);
  });

  test('new health metrics are appended after the stored ones', () {
    // Stored as an integer index: the first two values must never move.
    expect(HealthMetric.steps.index, 0);
    expect(HealthMetric.activeCalories.index, 1);
    expect(
      HealthMetric.sleep.index,
      greaterThan(HealthMetric.activeCalories.index),
    );
    expect(
      HealthMetric.workoutMinutes.index,
      greaterThan(HealthMetric.sleep.index),
    );
    expect(
      HealthMetric.distance.index,
      greaterThan(HealthMetric.workoutMinutes.index),
    );
  });

  test('healthSleepWindow starts yesterday evening and ends now', () {
    final now = DateTime(2026, 12, 22, 8, 30);
    final window = healthSleepWindow(now);
    expect(window.start, DateTime(2026, 12, 21, 18));
    expect(window.end, now);
  });

  test('clippedDurationMs counts only the overlap with the window', () {
    final start = DateTime(2026, 12, 22);
    final end = DateTime(2026, 12, 23);

    // Fully inside.
    expect(
      clippedDurationMs(
        DateTime(2026, 12, 22, 8),
        DateTime(2026, 12, 22, 9),
        start: start,
        end: end,
      ),
      3600000,
    );
    // Starts before the window.
    expect(
      clippedDurationMs(
        DateTime(2026, 12, 21, 23),
        DateTime(2026, 12, 22, 1),
        start: start,
        end: end,
      ),
      3600000,
    );
    // Ends after the window.
    expect(
      clippedDurationMs(
        DateTime(2026, 12, 22, 23),
        DateTime(2026, 12, 23, 1),
        start: start,
        end: end,
      ),
      3600000,
    );
    // No overlap at all.
    expect(
      clippedDurationMs(
        DateTime(2026, 12, 20, 22),
        DateTime(2026, 12, 20, 23),
        start: start,
        end: end,
      ),
      0,
    );
  });

  test('a night crossing midnight counts in full inside the sleep window', () {
    final now = DateTime(2026, 12, 22, 8);
    final window = healthSleepWindow(now);
    final raw = clippedDurationMs(
      DateTime(2026, 12, 21, 23),
      DateTime(2026, 12, 22, 7),
      start: window.start,
      end: window.end,
    );

    expect(normalizeHealthValue(HealthMetric.sleep, raw), 8);
  });

  test('sleep before the window starts is clipped', () {
    final now = DateTime(2026, 12, 22, 8);
    final window = healthSleepWindow(now);
    final raw = clippedDurationMs(
      DateTime(2026, 12, 21, 17),
      DateTime(2026, 12, 21, 19),
      start: window.start,
      end: window.end,
    );

    expect(normalizeHealthValue(HealthMetric.sleep, raw), 1);
  });

  test('a workout crossing midnight counts only today', () {
    final window = healthDayWindow(DateTime(2026, 12, 22, 10));
    final raw = clippedDurationMs(
      DateTime(2026, 12, 21, 23, 30),
      DateTime(2026, 12, 22, 0, 30),
      start: window.start,
      end: window.end,
    );

    expect(normalizeHealthValue(HealthMetric.workoutMinutes, raw), 30);
  });
}
