import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/habit_timer_state.dart';

/// Device-local persistence for running habit timers: one JSON blob per
/// habit under [prefix]. SharedPreferences keeps the session across
/// navigation and app kills; the database only ever sees the final check-in.
///
/// Corrupt or half-written entries are treated as absent (a timer is
/// disposable state, never worth crashing the app over).
class TimerSessionStore {
  TimerSessionStore(this._prefs);

  /// Key prefix for every timer session; the habit id follows it.
  static const String prefix = 'habit_timer.';

  final SharedPreferences _prefs;

  String _key(int habitId) => '$prefix$habitId';

  /// The stored session for [habitId], or null when none or corrupt.
  HabitTimerState? load(int habitId) {
    final raw = _prefs.getString(_key(habitId));
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) return null;
      return HabitTimerState.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  /// Every readable session; corrupt entries are skipped.
  List<HabitTimerState> loadAll() {
    final sessions = <HabitTimerState>[];
    for (final key in _prefs.getKeys()) {
      if (!key.startsWith(prefix)) continue;
      final habitId = int.tryParse(key.substring(prefix.length));
      if (habitId == null) continue;
      final session = load(habitId);
      if (session != null) sessions.add(session);
    }
    return sessions;
  }

  /// Persists (or replaces) [state]'s habit entry.
  Future<void> save(HabitTimerState state) {
    return _prefs.setString(_key(state.habitId), jsonEncode(state.toJson()));
  }

  /// Removes [habitId]'s entry.
  Future<void> clear(int habitId) => _prefs.remove(_key(habitId));

  /// Re-reads the platform store into this isolate's cache.
  ///
  /// The notification background isolate writes timer entries through its own
  /// connection; without a reload this isolate would keep serving its stale
  /// copy (and could re-log a session the background already finished).
  Future<void> reload() => _prefs.reload();
}
