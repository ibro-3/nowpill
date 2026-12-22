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

  group('compareUpNext', () {
    UpNextFacts facts({
      int habitId = 0,
      String name = 'Habit',
      int sortOrder = 0,
      bool checkedToday = false,
      int? reminder,
      String? stackedAfter,
      bool anchorChecked = false,
      int streak = 0,
      int? usualHour,
    }) {
      return UpNextFacts(
        habitId: habitId,
        name: name,
        sortOrder: sortOrder,
        checkedToday: checkedToday,
        reminderMinutes: reminder,
        stackedAfterUuid: stackedAfter,
        anchorCheckedToday: anchorChecked,
        currentStreak: streak,
        usualHour: usualHour,
      );
    }

    int rank(
      UpNextFacts a,
      UpNextFacts b, {
      int now = 10 * 60,
      HabitSort sort = HabitSort.manual,
    }) {
      return compareUpNext(a, b, nowMinutes: now, sort: sort);
    }

    test('a reminder due now leads a stacked habit', () {
      final remembered = facts(reminder: 9 * 60);
      final stacked = facts(stackedAfter: 'anchor', anchorChecked: true);
      expect(rank(remembered, stacked), lessThan(0));
      expect(rank(stacked, remembered), greaterThan(0));
    });

    test('stacked leads a long streak when no reminder is due', () {
      final stacked = facts(stackedAfter: 'anchor', anchorChecked: true);
      final streaking = facts(streak: 30, usualHour: 8);
      expect(rank(stacked, streaking, now: 12 * 60), lessThan(0));
      expect(rank(streaking, stacked, now: 12 * 60), greaterThan(0));
    });

    test('the stronger at-risk streak leads', () {
      final long = facts(streak: 30, usualHour: 8);
      final short = facts(streak: 3, usualHour: 8);
      expect(rank(long, short, now: 12 * 60), lessThan(0));
      expect(rank(short, long, now: 12 * 60), greaterThan(0));
    });

    test('ties fall back to the manual order', () {
      expect(rank(facts(sortOrder: 0), facts(sortOrder: 1)), lessThan(0));
      expect(rank(facts(sortOrder: 2), facts(sortOrder: 1)), greaterThan(0));
    });

    test('checked habits never win', () {
      final checked = facts(
        sortOrder: 0,
        checkedToday: true,
        reminder: 9 * 60,
        stackedAfter: 'anchor',
        anchorChecked: true,
        streak: 30,
        usualHour: 8,
      );
      final open = facts(sortOrder: 9);
      expect(rank(checked, open, now: 12 * 60), greaterThan(0));
      expect(rank(open, checked, now: 12 * 60), lessThan(0));
    });

    test('at-risk starts exactly 120 minutes after the usual hour', () {
      final long = facts(streak: 30, usualHour: 9, sortOrder: 1);
      final short = facts(streak: 3, usualHour: 9, sortOrder: 0);
      // 11:00 is 09:00 + 120: the streak already counts.
      expect(rank(long, short, now: 11 * 60), lessThan(0));
      // One minute earlier neither is at risk, so manual order decides.
      expect(rank(long, short, now: 11 * 60 - 1), greaterThan(0));
    });

    test('a reminder just before midnight is still due after it', () {
      final lateEvening = facts(reminder: 23 * 60 + 30, sortOrder: 1);
      final laterToday = facts(reminder: 13 * 60, sortOrder: 0);
      // At 00:30 the 23:30 reminder is one hour overdue, while 13:00 today
      // has not happened yet: only the first counts as due.
      expect(rank(lateEvening, laterToday, now: 30), lessThan(0));
      expect(rank(laterToday, lateEvening, now: 30), greaterThan(0));
    });

    test('a reminder earlier the same day stays due all day', () {
      final morning = facts(reminder: 9 * 60);
      final none = facts();
      expect(rank(morning, none, now: 22 * 60), lessThan(0));
    });

    test('the reminder time feeds the same at-risk threshold', () {
      final long = facts(streak: 30, reminder: 9 * 60, sortOrder: 1);
      final short = facts(streak: 3, reminder: 9 * 60, sortOrder: 0);
      expect(rank(long, short, now: 11 * 60), lessThan(0));
      expect(rank(long, short, now: 11 * 60 - 1), greaterThan(0));
    });

    test('at-risk waits for the later of usual hour and reminder', () {
      final long = facts(
        streak: 30,
        usualHour: 9,
        reminder: 8 * 60,
        sortOrder: 1,
      );
      final short = facts(
        streak: 3,
        usualHour: 9,
        reminder: 8 * 60,
        sortOrder: 0,
      );
      // 08:00 + 120 has passed, but the 09:00 usual hour has not.
      expect(rank(long, short, now: 10 * 60 + 30), greaterThan(0));
      expect(rank(long, short, now: 11 * 60), lessThan(0));
    });

    test('a streak with no known time is never at risk', () {
      final long = facts(streak: 30, sortOrder: 1);
      final short = facts(streak: 3, sortOrder: 0);
      expect(rank(long, short, now: 23 * 60), greaterThan(0));
    });

    test('the final tiebreak honors the chosen sort', () {
      final zeta = facts(name: 'Zeta', sortOrder: 0);
      final alpha = facts(name: 'Alpha', sortOrder: 1);
      expect(rank(zeta, alpha), lessThan(0));
      expect(rank(zeta, alpha, sort: HabitSort.name), greaterThan(0));
    });
  });
}
