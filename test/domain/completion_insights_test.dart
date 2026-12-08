import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/insights_engine.dart';

void main() {
  group('usualCompletionHour', () {
    List<DateTime> atHours(List<int> hours) => [
      for (final h in hours) DateTime(2026, 12, 1, h, 30),
    ];

    test('returns the median hour', () {
      expect(usualCompletionHour(atHours([7, 7, 8, 7, 9])), 7);
      expect(usualCompletionHour(atHours([6, 7, 8, 9, 10])), 8);
    });

    test('even sample counts take the upper middle hour', () {
      expect(usualCompletionHour(atHours([6, 7, 8, 9, 10, 11])), 9);
    });

    test('below the minimum sample count returns null', () {
      expect(usualCompletionHour(atHours([7, 7, 7, 7])), isNull);
      expect(usualCompletionHour(atHours([7, 8]), minSamples: 2), 8);
    });

    test('empty input returns null', () {
      expect(usualCompletionHour(const []), isNull);
    });
  });

  group('averageMood', () {
    test('means the non-null moods', () {
      expect(averageMood([4, null, 2, 5]), closeTo(11 / 3, 1e-9));
      expect(averageMood([3]), 3);
    });

    test('all-null or empty returns null', () {
      expect(averageMood([null, null]), isNull);
      expect(averageMood(const []), isNull);
    });
  });
}
