import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/core/platform/health_service.dart';
import 'package:nowpill/core/time/now_provider.dart';
import 'package:nowpill/features/today/selected_day.dart';

void main() {
  test('following today recomputes when the clock provider rolls over', () {
    var now = DateTime(2026, 12, 16, 23, 59);
    final container = ProviderContainer(
      overrides: [nowProvider.overrideWith((ref) => now)],
    );
    addTearDown(container.dispose);

    expect(container.read(selectedDayValueProvider), DateTime(2026, 12, 16));
    now = DateTime(2026, 12, 17, 0, 1);
    container.invalidate(nowProvider);
    expect(container.read(selectedDayValueProvider), DateTime(2026, 12, 17));
  });

  test('a pinned day does not move at midnight', () {
    var now = DateTime(2026, 12, 16, 23, 59);
    final container = ProviderContainer(
      overrides: [nowProvider.overrideWith((ref) => now)],
    );
    addTearDown(container.dispose);

    container.read(selectedDayProvider.notifier).select(DateTime(2026, 12, 10));
    now = DateTime(2026, 12, 17, 0, 1);
    container.invalidate(nowProvider);
    expect(container.read(selectedDayValueProvider), DateTime(2026, 12, 10));
  });

  group('healthDayWindow', () {
    test('is local midnight to the next calendar midnight', () {
      final window = healthDayWindow(DateTime(2026, 12, 16, 14, 5));
      expect(window.start, DateTime(2026, 12, 16));
      expect(window.end, DateTime(2026, 12, 17));
    });

    test('ends on the next calendar day across a DST change', () {
      // US spring-forward is 2026-03-08: a plain Duration(days: 1) would end
      // at 01:00 on the 9th there. Run under TZ=America/New_York to exercise.
      final window = healthDayWindow(DateTime(2026, 3, 8, 12));
      expect(window.end, DateTime(2026, 3, 9));
    });
  });
}
