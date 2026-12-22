import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/timers/timer_session_store.dart';
import 'package:nowpill/domain/habit_timer_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Device-local timer persistence (v0.70): one JSON blob per habit under a
/// stable prefix, tolerant of corrupt entries written by older builds.
void main() {
  late SharedPreferences prefs;
  late TimerSessionStore store;

  HabitTimerState session(
    int habitId, {
    int minutes = 5,
    bool running = true,
  }) => HabitTimerState(
    habitId: habitId,
    dayKey: '2026-12-22',
    target: const Duration(minutes: 10),
    startedAt: DateTime(2026, 12, 22, 9),
    accumulated: Duration(minutes: minutes),
    running: running,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    store = TimerSessionStore(prefs);
  });

  test('save then load keeps every field', () async {
    final state = session(7, minutes: 4, running: false);

    await store.save(state);
    final loaded = store.load(7);

    expect(loaded, isNotNull);
    expect(loaded!.toJson(), state.toJson());
  });

  test('a habit without a session loads null', () {
    expect(store.load(42), isNull);
  });

  test('loadAll returns every saved session', () async {
    await store.save(session(1));
    await store.save(session(2, running: false));

    final all = store.loadAll();

    expect(all.map((s) => s.habitId), unorderedEquals([1, 2]));
    expect(all.firstWhere((s) => s.habitId == 2).running, isFalse);
  });

  test('clear removes one session and leaves the others', () async {
    await store.save(session(1));
    await store.save(session(2));

    await store.clear(1);

    expect(store.load(1), isNull);
    expect(store.load(2), isNotNull);
    expect(store.loadAll().map((s) => s.habitId), [2]);
  });

  test('keys use the documented prefix', () async {
    await store.save(session(7));

    expect(prefs.getKeys(), contains('${TimerSessionStore.prefix}7'));
  });

  test('corrupt JSON returns null and is skipped by loadAll', () async {
    await store.save(session(1));
    await prefs.setString('${TimerSessionStore.prefix}2', '{not json');
    await prefs.setString('${TimerSessionStore.prefix}3', '{"habitId": "x"}');

    expect(store.load(2), isNull);
    expect(store.load(3), isNull);
    expect(store.loadAll().map((s) => s.habitId), [1]);
  });

  test('reload picks up another isolate\'s writes', () async {
    await store.save(session(1));
    // The notification background isolate rewrote the platform store while
    // this isolate kept its cached copy.
    SharedPreferences.setMockInitialValues({});
    expect(store.load(1), isNotNull);

    await store.reload();

    expect(store.load(1), isNull);
  });

  test('unrelated preference keys are ignored', () async {
    await prefs.setString('settings.themeMode', 'dark');
    await prefs.setString('habit_timer', 'not a session');

    expect(store.loadAll(), isEmpty);
  });
}
