import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/time_blocks.dart';

void main() {
  const morning = TimeBlockDef(
    routineId: 1,
    name: 'Morning',
    startMinute: 6 * 60,
    endMinute: 10 * 60,
  );

  test('timeBlockAt: 07:30 inside 06:00-10:00 block; 05:59 outside', () {
    expect(timeBlockAt(const [morning], DateTime(2026, 12, 7, 7, 30)), morning);
    expect(timeBlockAt(const [morning], DateTime(2026, 12, 7, 5, 59)), isNull);
    // Start is inclusive, end is exclusive.
    expect(timeBlockAt(const [morning], DateTime(2026, 12, 7, 6, 0)), morning);
    expect(timeBlockAt(const [morning], DateTime(2026, 12, 7, 10, 0)), isNull);
    expect(timeBlockAt(const [morning], DateTime(2026, 12, 7, 9, 59)), morning);
  });

  test('overlap picks earliest startMinute', () {
    const later = TimeBlockDef(
      routineId: 2,
      name: 'Later',
      startMinute: 9 * 60,
      endMinute: 12 * 60,
    );
    // 09:30 is inside both; the 06:00 block wins regardless of list order.
    expect(
      timeBlockAt(const [later, morning], DateTime(2026, 12, 7, 9, 30)),
      morning,
    );
    expect(
      timeBlockAt(const [morning, later], DateTime(2026, 12, 7, 9, 30)),
      morning,
    );
    // 11:00 is only inside the later block.
    expect(
      timeBlockAt(const [morning, later], DateTime(2026, 12, 7, 11, 0)),
      later,
    );
  });

  test('equal starts tie-break by earliest end, then routine id', () {
    const wide = TimeBlockDef(
      routineId: 3,
      name: 'Wide',
      startMinute: 6 * 60,
      endMinute: 12 * 60,
    );
    const narrow = TimeBlockDef(
      routineId: 4,
      name: 'Narrow',
      startMinute: 6 * 60,
      endMinute: 8 * 60,
    );
    expect(
      timeBlockAt(const [wide, narrow], DateTime(2026, 12, 7, 7, 0)),
      narrow,
    );
  });

  test('null start/end routines never match', () {
    expect(
      timeBlockDefForRoutine(
        routineId: 9,
        name: 'Unblocked',
        startMinute: null,
        endMinute: 600,
      ),
      isNull,
    );
    expect(
      timeBlockDefForRoutine(
        routineId: 9,
        name: 'Unblocked',
        startMinute: 360,
        endMinute: null,
      ),
      isNull,
    );
    expect(
      timeBlockDefForRoutine(
        routineId: 9,
        name: 'Unblocked',
        startMinute: null,
        endMinute: null,
      ),
      isNull,
    );
    // A null-endpoint routine contributes no block, so nothing can match it.
    final blocks = <TimeBlockDef?>[
      timeBlockDefForRoutine(
        routineId: 9,
        name: 'Unblocked',
        startMinute: null,
        endMinute: null,
      ),
    ].nonNulls.toList();
    expect(timeBlockAt(blocks, DateTime(2026, 12, 7, 7, 30)), isNull);
  });

  test('invalid ranges (start >= end, out of day) produce no block', () {
    expect(isValidTimeBlockRange(600, 600), isFalse);
    expect(isValidTimeBlockRange(601, 600), isFalse);
    expect(isValidTimeBlockRange(360, 600), isTrue);
    expect(isValidTimeBlockRange(-1, 600), isFalse);
    expect(isValidTimeBlockRange(0, 1441), isFalse);
    expect(
      timeBlockDefForRoutine(
        routineId: 5,
        name: 'Backwards',
        startMinute: 600,
        endMinute: 360,
      ),
      isNull,
    );
  });

  test('empty block list matches nothing', () {
    expect(timeBlockAt(const [], DateTime(2026, 12, 7, 7, 30)), isNull);
  });
}
