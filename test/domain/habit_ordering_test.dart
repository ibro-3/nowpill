import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/habit_ordering.dart';

/// One shared ordering for the Habits feed and Today, so the two screens can
/// never disagree about what "sorted by name" means.
void main() {
  int compare({
    HabitSort sort = HabitSort.manual,
    int aSortOrder = 0,
    int bSortOrder = 0,
    String aName = 'A',
    String bName = 'B',
    int? aReminder,
    int? bReminder,
    int aStreak = 0,
    int bStreak = 0,
  }) {
    return compareHabitOrder(
      sort: sort,
      aSortOrder: aSortOrder,
      bSortOrder: bSortOrder,
      aName: aName,
      bName: bName,
      aReminderMinutes: aReminder,
      bReminderMinutes: bReminder,
      aStreak: aStreak,
      bStreak: bStreak,
    );
  }

  test('manual sort follows the stored sort order', () {
    expect(compare(aSortOrder: 0, bSortOrder: 1), lessThan(0));
    expect(compare(aSortOrder: 2, bSortOrder: 1), greaterThan(0));
  });

  test('name sort is case- and accent-insensitive', () {
    expect(
      compare(sort: HabitSort.name, aName: 'ébano', bName: 'Echo'),
      lessThan(0),
    );
    expect(compare(sort: HabitSort.name, aName: 'Read', bName: 'read'), 0);
  });

  test('next due puts the earliest reminder first', () {
    expect(
      compare(sort: HabitSort.nextDue, aReminder: 540, bReminder: 720),
      lessThan(0),
    );
    expect(
      compare(sort: HabitSort.nextDue, aReminder: 720, bReminder: 540),
      greaterThan(0),
    );
  });

  test('next due puts habits without a reminder last', () {
    expect(
      compare(sort: HabitSort.nextDue, aReminder: null, bReminder: 720),
      greaterThan(0),
    );
    expect(
      compare(sort: HabitSort.nextDue, aReminder: 720, bReminder: null),
      lessThan(0),
    );
  });

  test('streak sort puts the strongest streak first', () {
    expect(
      compare(sort: HabitSort.streak, aStreak: 3, bStreak: 9),
      greaterThan(0),
    );
    expect(
      compare(sort: HabitSort.streak, aStreak: 9, bStreak: 3),
      lessThan(0),
    );
  });

  test('equal keys fall back to manual order, then name', () {
    expect(
      compare(
        sort: HabitSort.name,
        aName: 'Same',
        bName: 'Same',
        aSortOrder: 0,
        bSortOrder: 1,
      ),
      lessThan(0),
    );
    expect(
      compare(
        sort: HabitSort.name,
        aName: 'Beta',
        bName: 'Alpha',
        aSortOrder: 1,
        bSortOrder: 1,
      ),
      greaterThan(0),
    );
  });
}
