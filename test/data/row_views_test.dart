import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/row_views.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/vacation.dart' as domain;

/// The row-to-domain views shared by providers, reminders and the widget
/// snapshot. They used to be three hand-written copies that disagreed.
void main() {
  final stamp = DateTime.utc(2026, 12, 1);

  test('period rows keep uuid and updatedAt', () {
    final row = VacationPeriod(
      id: 1,
      uuid: 'p1',
      updatedAt: stamp,
      startDate: '2026-12-01',
      endDate: '2026-12-03',
      allHabits: false,
    );
    final period = row.domainPeriod;
    expect(period.uuid, 'p1');
    expect(period.updatedAt, stamp.millisecondsSinceEpoch);
    expect(period.allHabits, isFalse);
  });

  test('a scoped vacation still pauses its target after mapping', () {
    final period = VacationPeriod(
      id: 1,
      uuid: 'p1',
      updatedAt: stamp,
      startDate: '2026-12-01',
      endDate: '2026-12-03',
      allHabits: false,
    ).domainPeriod;
    final scope = VacationScope(
      id: 1,
      uuid: 's1',
      updatedAt: stamp,
      periodUuid: 'p1',
      targetKind: VacationTargetKind.habit,
      targetUuid: 'habit-1',
    ).domainScope;

    final paused = domain.resolvePausedDates(
      periods: [period],
      scopes: [scope],
      habitUuid: 'habit-1',
      windowStart: DateTime(2026, 12, 1),
      windowEnd: DateTime(2026, 12, 31),
    );
    expect(paused, {'2026-12-01', '2026-12-02', '2026-12-03'});
  });

  test('check-in grouping keeps days and amounts per habit', () {
    final checkins = [
      HabitCheckin(
        id: 1,
        uuid: 'c1',
        updatedAt: stamp,
        habitId: 1,
        habitUuid: 'h1',
        date: '2026-12-01',
        amount: 2,
      ),
      HabitCheckin(
        id: 2,
        uuid: 'c2',
        updatedAt: stamp,
        habitId: 1,
        habitUuid: 'h1',
        date: '2026-12-02',
      ),
      HabitCheckin(
        id: 3,
        uuid: 'c3',
        updatedAt: stamp,
        habitId: 2,
        habitUuid: 'h2',
        date: '2026-12-01',
        amount: 5,
      ),
    ];
    expect(checkedDaysByHabit(checkins), {
      1: {'2026-12-01', '2026-12-02'},
      2: {'2026-12-01'},
    });
    expect(amountsByHabit(checkins), {
      1: {'2026-12-01': 2},
      2: {'2026-12-01': 5},
    });
  });
}
