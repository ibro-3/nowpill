import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/time/now_provider.dart';
import '../../domain/date_utils.dart';

/// The day the Today dashboard is showing.
///
/// `null` means "follow the real today", so the dashboard advances across
/// midnight without the user doing anything. Picking a day stores a date-only
/// value.
class SelectedDayNotifier extends Notifier<DateTime?> {
  @override
  DateTime? build() => null;

  /// Show [day] (time components ignored).
  ///
  /// Picking the real today clears the pin instead of storing today's date:
  /// a pinned today would still read as "not today" to
  /// [isViewingTodayProvider] and lock the dashboard read-only.
  void select(DateTime day) {
    final date = dateOnly(day);
    state = date == dateOnly(DateTime.now()) ? null : date;
  }

  /// Return to the real today.
  void resetToToday() => state = null;
}

final selectedDayProvider = NotifierProvider<SelectedDayNotifier, DateTime?>(
  SelectedDayNotifier.new,
);

/// The selected day resolved to a concrete local date.
///
/// When following the real today this re-resolves at the next local midnight
/// (through [nowProvider]), so an app left open overnight rolls over instead
/// of freezing yesterday.
final selectedDayValueProvider = Provider<DateTime>((ref) {
  final picked = ref.watch(selectedDayProvider);
  if (picked != null) return picked;
  return dateOnly(ref.watch(nowProvider));
});

/// Whether the dashboard is showing the real today (no explicit pick).
final isViewingTodayProvider = Provider<bool>((ref) {
  return ref.watch(selectedDayProvider) == null;
});
