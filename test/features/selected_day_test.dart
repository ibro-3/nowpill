import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/features/today/selected_day.dart';

void main() {
  test('defaults to the real today and isViewingToday is true', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(selectedDayProvider), isNull);
    expect(c.read(isViewingTodayProvider), isTrue);
    expect(
      formatDate(c.read(selectedDayValueProvider)),
      formatDate(DateTime.now()),
    );
  });

  test('select normalizes the real today back to following the clock', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final now = DateTime.now();
    // Time components must not matter: any moment of today is still today.
    final today = DateTime(now.year, now.month, now.day, 18, 45);
    final yesterday = DateTime(now.year, now.month, now.day - 1, 9, 5);

    c.read(selectedDayProvider.notifier).select(today);
    expect(c.read(selectedDayProvider), isNull);
    expect(c.read(isViewingTodayProvider), isTrue);

    c.read(selectedDayProvider.notifier).select(yesterday);
    expect(c.read(selectedDayProvider), dateOnly(yesterday));
    expect(c.read(isViewingTodayProvider), isFalse);
  });

  test('select stores a date-only value and reset returns to today', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(selectedDayProvider.notifier).select(DateTime(2026, 11, 29, 15, 30));
    expect(c.read(selectedDayProvider), DateTime(2026, 11, 29));
    expect(c.read(isViewingTodayProvider), isFalse);
    expect(c.read(selectedDayValueProvider), DateTime(2026, 11, 29));
    c.read(selectedDayProvider.notifier).resetToToday();
    expect(c.read(selectedDayProvider), isNull);
    expect(c.read(isViewingTodayProvider), isTrue);
  });
}
