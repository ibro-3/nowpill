import '../../domain/date_utils.dart';
import '../db/app_database.dart';
import '../repositories/habit_repository.dart';
import 'widget_bridge_service.dart';
import 'widget_snapshot.dart';
import 'widget_snapshot_controller.dart';

// The background entry point touches dart:ffi (via drift/native), so it lives
// behind a conditional export: native platforms get the real handler, web a
// no-op. Only Android's Kotlin receiver ever launches it.
export 'widget_action_stub.dart'
    if (dart.library.io) 'widget_action_native.dart';

/// The widget check-in action id, shared by the Android broadcast receiver
/// and the Dart handler.
const String kWidgetActionCheck = 'check';

/// The name-based check-in action id, used by the automation broadcast
/// (`checkName:<habit name>`). Habits are resolved case-insensitively;
/// ties break by (sortOrder, id), lowest first.
const String kWidgetActionCheckName = 'checkName';

/// Parses a widget/automation action payload. Two shapes are accepted:
/// `check:<habitId>` and `checkName:<habit name>`. The name shape splits on
/// the FIRST colon only (names may contain colons) and is trimmed; an empty
/// name is rejected. Null when malformed or unknown.
({String action, int? habitId, String? habitName})? parseWidgetActionPayload(
  String? payload,
) {
  if (payload == null || payload.isEmpty) return null;
  final colon = payload.indexOf(':');
  if (colon < 0) return null;
  final action = payload.substring(0, colon);
  final rest = payload.substring(colon + 1);
  if (action == kWidgetActionCheck) {
    // Classic shape: exactly one field, a plain integer id.
    final parts = payload.split(':');
    if (parts.length != 2) return null;
    final id = int.tryParse(parts[1]);
    if (id == null) return null;
    return (action: kWidgetActionCheck, habitId: id, habitName: null);
  }
  if (action == kWidgetActionCheckName) {
    final name = rest.trim();
    if (name.isEmpty) return null;
    // Both shapes are check-ins; the discriminator is which field is set.
    return (action: kWidgetActionCheck, habitId: null, habitName: name);
  }
  return null;
}

/// Checks a habit in by name (see [kWidgetActionCheckName]). Only active
/// habits match; when several share a name the one with the lowest
/// (sortOrder, id) wins. Returns the fresh snapshot, or null when nothing
/// matches or anything fails (guarded, never throws).
Future<WidgetSnapshot?> applyWidgetCheckInByName(
  AppDatabase db,
  String name,
) async {
  try {
    final habits = HabitRepository(db);
    final target = name.toLowerCase();
    final candidates =
        (await habits.getAll())
            .where(
              (h) => h.archivedAt == null && h.name.toLowerCase() == target,
            )
            .toList()
          ..sort((a, b) {
            final byOrder = a.sortOrder.compareTo(b.sortOrder);
            return byOrder != 0 ? byOrder : a.id.compareTo(b.id);
          });
    if (candidates.isEmpty) return null;
    return await applyWidgetCheckIn(db, candidates.first.id);
  } catch (_) {
    // Guarded.
    return null;
  }
}

/// Applies a widget check-in through the repository (so `updatedAt` is
/// stamped and sync picks it up) and returns the recomputed snapshot, or
/// null when the habit is missing/archived or anything failed. The caller
/// decides how to deliver the snapshot: the background isolate hands the
/// JSON to Kotlin over the action channel (the headless engine has no widget
/// bridge handler); the foreground path pushes through the normal bridge.
/// Guarded: a failed action must never crash the caller.
Future<WidgetSnapshot?> applyWidgetCheckIn(AppDatabase db, int habitId) async {
  try {
    final habits = HabitRepository(db);
    final habit = await habits.getById(habitId);
    if (habit == null || habit.archivedAt != null) return null;
    // Measurable habits: a widget check completes the whole goal (same rule
    // as the notification Done action).
    await habits.checkIn(
      habitId,
      formatDate(DateTime.now()),
      amount: habit.targetAmount,
    );
    return await WidgetSnapshotController(
      habits: habits,
      bridge: WidgetBridgeService(),
    ).compute();
  } catch (_) {
    // Guarded.
    return null;
  }
}
