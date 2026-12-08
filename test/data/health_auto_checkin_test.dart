import 'package:flutter_test/flutter_test.dart';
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
}
