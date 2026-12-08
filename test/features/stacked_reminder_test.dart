import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/settings/app_settings.dart';
import 'package:nowpill/core/widgets/chip_hit_area.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/notifications/notification_service.dart';
import 'package:nowpill/data/notifications/reminder_coordinator.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/reminder_planner.dart';
import 'package:nowpill/features/habits/habit_editor_sheet.dart';
import 'package:timezone/timezone.dart' show TZDateTime;

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// Records scheduling calls by notification id (same-id reschedules replace,
/// mirroring the OS plugin) instead of touching a platform plugin.
class RecordingNotificationService extends NotificationService {
  RecordingNotificationService() : super();

  final Map<int, ReminderOccurrence> byId = {};

  /// Number of [scheduleAll] calls entered (used by the interleaving test
  /// to know the concurrent call has reached the gate).
  int scheduleEntries = 0;

  /// When set, [scheduleAll] awaits this before recording, simulating a
  /// slow platform schedule call.
  Future<void>? scheduleGate;

  Iterable<ReminderOccurrence> get scheduled => byId.values;

  List<ReminderOccurrence> labelled(String label) =>
      byId.values.where((o) => o.label == label).toList();

  @override
  Future<void> cancelAll() async => byId.clear();

  @override
  Future<void> scheduleAll(
    Iterable<ReminderOccurrence> occurrences, {
    required int Function(ReminderOccurrence, int) idFor,
  }) async {
    scheduleEntries++;
    final gate = scheduleGate;
    if (gate != null) await gate;
    var slot = 0;
    for (final occ in occurrences) {
      byId[idFor(occ, slot)] = occ;
      slot++;
    }
  }
}

/// Records immediate-show vs zoned-schedule calls on the plugin the real
/// [NotificationService] talks to.
class RecordingPlugin implements FlutterLocalNotificationsPlugin {
  final List<(int, String?)> shown = [];
  final List<int> zonedScheduled = [];

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async => true;

  @override
  Future<void> show({
    required int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails,
    String? payload,
  }) async {
    shown.add((id, payload));
  }

  @override
  Future<void> zonedSchedule({
    required int id,
    required TZDateTime scheduledDate,
    required NotificationDetails notificationDetails,
    required AndroidScheduleMode androidScheduleMode,
    String? title,
    String? body,
    String? payload,
    DateTimeComponents? matchDateTimeComponents,
  }) async {
    zonedScheduled.add(id);
  }

  @override
  Future<void> cancelAll() async {}

  @override
  T? resolvePlatformSpecificImplementation<
    T extends FlutterLocalNotificationsPlatform
  >() => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Task 7: habit-stacking reminders and morning/evening briefings.
void main() {
  late AppDatabase db;
  late HabitRepository habits;
  late RecordingNotificationService notifications;

  // Mon 2026-11-23 08:00 — the fixed coordinator clock.
  final now = DateTime(2026, 11, 23, 8);
  final todayKey = formatDate(now);

  ReminderCoordinator makeCoordinator({
    AppSettings? settings,
    DateTime Function()? clock,
  }) {
    return ReminderCoordinator(
      habits: habits,
      notifications: notifications,
      clock: clock ?? () => now,
      settings: settings == null ? null : () => settings,
    );
  }

  Future<int> createStacked({
    required String name,
    int? afterId,
    int delayMinutes = 0,
  }) => habits.create(
    name: name,
    color: 0xFF2DD4A8,
    stackAfterHabitId: afterId,
    stackDelayMinutes: delayMinutes,
  );

  setUp(() {
    db = createTestDatabase();
    habits = HabitRepository(db);
    notifications = RecordingNotificationService();
  });

  tearDown(() async {
    await db.close();
  });

  group('ReminderCoordinator.onHabitCheckedIn', () {
    test(
      'schedules the stacked habit delayMinutes after the trigger',
      () async {
        final coordinator = makeCoordinator();
        addTearDown(coordinator.dispose);
        final triggerId = await createStacked(name: 'Meditate');
        final waterId = await createStacked(
          name: 'Water',
          afterId: triggerId,
          delayMinutes: 15,
        );

        await coordinator.onHabitCheckedIn(triggerId, todayKey);

        final occ = notifications.labelled('Water');
        expect(occ, hasLength(1));
        expect(occ.single.when, now.add(const Duration(minutes: 15)));
        expect(occ.single.itemId, waterId);
        expect(occ.single.dayKey, todayKey);
        expect(notifications.byId.keys, contains(stackedReminderId(waterId)));
      },
    );

    test('no-op when the target is already done today', () async {
      final coordinator = makeCoordinator();
      addTearDown(coordinator.dispose);
      final triggerId = await createStacked(name: 'Meditate');
      final waterId = await createStacked(
        name: 'Water',
        afterId: triggerId,
        delayMinutes: 15,
      );
      await habits.checkIn(waterId, todayKey);

      await coordinator.onHabitCheckedIn(triggerId, todayKey);
      expect(notifications.labelled('Water'), isEmpty);
    });

    test('no-op when the target is paused today', () async {
      final coordinator = makeCoordinator();
      addTearDown(coordinator.dispose);
      final triggerId = await createStacked(name: 'Meditate');
      await createStacked(name: 'Water', afterId: triggerId, delayMinutes: 15);
      await habits.createVacation(todayKey, todayKey);

      await coordinator.onHabitCheckedIn(triggerId, todayKey);
      expect(notifications.labelled('Water'), isEmpty);
    });

    test('no-op when the target is skipped today', () async {
      final coordinator = makeCoordinator();
      addTearDown(coordinator.dispose);
      final triggerId = await createStacked(name: 'Meditate');
      final waterId = await createStacked(
        name: 'Water',
        afterId: triggerId,
        delayMinutes: 15,
      );
      await habits.skipHabitDay(waterId, todayKey);

      await coordinator.onHabitCheckedIn(triggerId, todayKey);
      expect(notifications.labelled('Water'), isEmpty);
    });

    test('no-op when the target is archived', () async {
      final coordinator = makeCoordinator();
      addTearDown(coordinator.dispose);
      final triggerId = await createStacked(name: 'Meditate');
      final waterId = await createStacked(
        name: 'Water',
        afterId: triggerId,
        delayMinutes: 15,
      );
      await habits.archive(waterId);

      await coordinator.onHabitCheckedIn(triggerId, todayKey);
      expect(notifications.labelled('Water'), isEmpty);
    });

    test(
      'cycles fire at most once per completion (same id replaces)',
      () async {
        final coordinator = makeCoordinator();
        addTearDown(coordinator.dispose);
        // A stacks after B and B stacks after A: allowed, no loop — each
        // prompt is driven by a distinct user check-in.
        final aId = await createStacked(name: 'Alpha');
        final bId = await createStacked(name: 'Beta', afterId: aId);
        await habits.update(
          (await habits.getById(aId))!.copyWith(stackAfterHabitId: Value(bId)),
        );

        await coordinator.onHabitCheckedIn(aId, todayKey);
        expect(notifications.labelled('Beta'), hasLength(1));
        expect(notifications.labelled('Alpha'), isEmpty);

        await coordinator.onHabitCheckedIn(bId, todayKey);
        expect(notifications.labelled('Alpha'), hasLength(1));

        // Repeating the same completion replaces, never duplicates.
        await coordinator.onHabitCheckedIn(aId, todayKey);
        expect(notifications.labelled('Beta'), hasLength(1));
        expect(notifications.byId, hasLength(2));
      },
    );

    test(
      'zero-delay prompt overdue at reschedule is shown, not dropped',
      () async {
        var current = now;
        final coordinator = makeCoordinator(clock: () => current);
        addTearDown(coordinator.dispose);
        final triggerId = await createStacked(name: 'Meditate');
        await createStacked(name: 'Water', afterId: triggerId, delayMinutes: 0);

        await coordinator.onHabitCheckedIn(triggerId, todayKey);
        expect(notifications.labelled('Water'), hasLength(1));
        expect(notifications.labelled('Water').single.when, now);

        // The 0-delay prompt is already due when the debounced reschedule
        // runs (its cancelAll would have dismissed the immediate show): it
        // must be shown again, not silently dropped as overdue.
        current = now.add(const Duration(minutes: 1));
        await coordinator.rescheduleAll();
        expect(notifications.labelled('Water'), hasLength(1));

        // Once shown at reschedule it is delivered, so later reschedules
        // do not keep re-prompting.
        await coordinator.rescheduleAll();
        expect(notifications.labelled('Water'), isEmpty);
      },
    );

    test(
      'delivered stacked prompt aged past grace is not reposted on reschedule',
      () async {
        var current = now;
        final coordinator = makeCoordinator(clock: () => current);
        addTearDown(coordinator.dispose);
        final triggerId = await createStacked(name: 'Meditate');
        await createStacked(
          name: 'Water',
          afterId: triggerId,
          delayMinutes: 15,
        );

        await coordinator.onHabitCheckedIn(triggerId, todayKey);
        expect(notifications.labelled('Water'), hasLength(1));

        // Simulate OS delivery at 08:15 followed by a later check-in's
        // debounced reschedule at 08:20 (5 minutes past due, beyond the
        // overdue grace window): the pending entry must retire silently
        // instead of re-posting the already-delivered prompt.
        current = now.add(const Duration(minutes: 20));
        final entriesBefore = notifications.scheduleEntries;
        await coordinator.rescheduleAll();
        expect(notifications.labelled('Water'), isEmpty);
        expect(
          notifications.scheduleEntries,
          entriesBefore,
          reason: 'no schedule/show call for the delivered prompt',
        );

        // And it stays retired on subsequent reschedules.
        await coordinator.rescheduleAll();
        expect(notifications.labelled('Water'), isEmpty);
      },
    );

    test(
      'stale stacked prompt from yesterday is dropped even within grace',
      () async {
        var current = DateTime(2026, 11, 22, 23, 44);
        final coordinator = makeCoordinator(clock: () => current);
        addTearDown(coordinator.dispose);
        final triggerId = await createStacked(name: 'Meditate');
        await createStacked(
          name: 'Water',
          afterId: triggerId,
          delayMinutes: 15,
        );

        await coordinator.onHabitCheckedIn(triggerId, '2026-11-22');
        expect(notifications.labelled('Water'), hasLength(1));
        expect(notifications.labelled('Water').single.dayKey, '2026-11-22');

        // Two minutes past its 23:59 due time it is inside the grace
        // window, but its dayKey is yesterday: Done would backfill
        // yesterday, so it must retire silently instead of showing.
        current = DateTime(2026, 11, 23, 0, 1);
        await coordinator.rescheduleAll();
        expect(notifications.labelled('Water'), isEmpty);
        await coordinator.rescheduleAll();
        expect(notifications.labelled('Water'), isEmpty);
      },
    );

    test(
      'pending stacked prompt is dropped when target skipped before reschedule',
      () async {
        final coordinator = makeCoordinator();
        addTearDown(coordinator.dispose);
        final triggerId = await createStacked(name: 'Meditate');
        final waterId = await createStacked(
          name: 'Water',
          afterId: triggerId,
          delayMinutes: 15,
        );

        await coordinator.onHabitCheckedIn(triggerId, todayKey);
        expect(notifications.labelled('Water'), hasLength(1));

        await habits.skipHabitDay(waterId, todayKey);
        await coordinator.rescheduleAll();
        expect(notifications.labelled('Water'), isEmpty);
      },
    );

    test(
      'stacked prompt added mid-reschedule survives and re-applies later',
      () async {
        final coordinator = makeCoordinator();
        addTearDown(coordinator.dispose);
        final waterTriggerId = await createStacked(name: 'Meditate');
        await createStacked(
          name: 'Water',
          afterId: waterTriggerId,
          delayMinutes: 15,
        );
        final readTriggerId = await createStacked(name: 'Stretch');
        await createStacked(
          name: 'Read',
          afterId: readTriggerId,
          delayMinutes: 15,
        );

        await coordinator.onHabitCheckedIn(waterTriggerId, todayKey);
        expect(notifications.labelled('Water'), hasLength(1));

        // Block the reschedule's re-apply of Water inside scheduleAll,
        // then add Read's stacked prompt concurrently.
        notifications.scheduleEntries = 0;
        final gate = Completer<void>();
        notifications.scheduleGate = gate.future;
        final reschedule = coordinator.rescheduleAll();
        // Wait until the reschedule has snapshotted the pending map and
        // is blocked re-applying Water inside scheduleAll.
        for (var i = 0; i < 100 && notifications.scheduleEntries < 1; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(notifications.scheduleEntries, greaterThanOrEqualTo(1));
        final concurrent = coordinator.onHabitCheckedIn(
          readTriggerId,
          todayKey,
        );
        for (var i = 0; i < 100 && notifications.scheduleEntries < 2; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(notifications.scheduleEntries, greaterThanOrEqualTo(2));
        notifications.scheduleGate = null;
        gate.complete();
        await reschedule;
        await concurrent;
        expect(notifications.labelled('Water'), hasLength(1));
        expect(notifications.labelled('Read'), hasLength(1));

        // Both pending prompts must still be intact for the next
        // reschedule (which cancels everything first): the mid-reschedule
        // addition must not be wiped.
        await coordinator.rescheduleAll();
        expect(notifications.labelled('Water'), hasLength(1));
        expect(notifications.labelled('Read'), hasLength(1));
      },
    );
  });

  group('stream-diff stacking trigger', () {
    test(
      'historical check-in added after launch does not fire; today does',
      () async {
        final coordinator = makeCoordinator();
        addTearDown(coordinator.dispose);
        final triggerId = await createStacked(name: 'Meditate');
        await createStacked(
          name: 'Water',
          afterId: triggerId,
          delayMinutes: 15,
        );

        coordinator.start();
        // Let the first (seeding) check-in emission land.
        await Future<void>.delayed(const Duration(milliseconds: 400));

        // A backfill/restore-style historical row: diffs as new, but its
        // day is not today, so no stacked prompt may fire for it.
        await habits.checkIn(triggerId, '2026-11-22');
        await Future<void>.delayed(const Duration(milliseconds: 700));
        expect(notifications.labelled('Water'), isEmpty);

        // A genuine today completion still fires.
        await habits.checkIn(triggerId, todayKey);
        await Future<void>.delayed(const Duration(milliseconds: 700));
        final occ = notifications.labelled('Water');
        expect(occ, hasLength(1));
        expect(occ.single.dayKey, todayKey);
      },
    );
  });

  group('NotificationService due occurrences', () {
    ReminderOccurrence dueOccurrence() => ReminderOccurrence(
      when: DateTime.now().subtract(const Duration(minutes: 1)),
      label: 'Water',
      itemId: 7,
      dayKey: todayKey,
    );

    test('past-due occurrence shows now instead of zoned-scheduling', () async {
      final plugin = RecordingPlugin();
      final service = NotificationService(plugin: plugin);
      final occ = dueOccurrence();

      await service.scheduleAll([occ], idFor: (_, _) => 42);

      expect(plugin.shown, [(42, occ.payload)]);
      expect(plugin.zonedScheduled, isEmpty);
    });

    test(
      'past-due occurrence shows now on the timer-fallback platform',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final plugin = RecordingPlugin();
        final service = NotificationService(plugin: plugin);
        final occ = dueOccurrence();

        await service.scheduleAll([occ], idFor: (_, _) => 42);

        expect(plugin.shown, [(42, occ.payload)]);
        expect(plugin.zonedScheduled, isEmpty);
      },
    );

    test('future occurrence still zoned-schedules', () async {
      final plugin = RecordingPlugin();
      final service = NotificationService(plugin: plugin);
      final occ = ReminderOccurrence(
        when: DateTime.now().add(const Duration(hours: 1)),
        label: 'Water',
        itemId: 7,
        dayKey: todayKey,
      );

      await service.scheduleAll([occ], idFor: (_, _) => 42);

      expect(plugin.shown, isEmpty);
      expect(plugin.zonedScheduled, [42]);
    });
  });

  group('briefings', () {
    test('morning briefing summarizes habits due today', () async {
      final coordinator = makeCoordinator(
        settings: const AppSettings(briefingMorningMinute: 9 * 60),
      );
      addTearDown(coordinator.dispose);
      await createStacked(name: 'Meditate');
      await createStacked(name: 'Water');

      await coordinator.rescheduleAll();

      final briefings = notifications.scheduled
          .where((o) => o.payload.startsWith('briefing:'))
          .toList();
      expect(briefings, isNotEmpty);
      expect(briefings.first.when, DateTime(2026, 11, 23, 9));
      expect(briefings.first.label, '2 habits due today');
      // One occurrence per day across the planning horizon.
      expect(briefings, hasLength(kHabitReminderHorizon));
    });

    test('briefing count excludes habits already done today', () async {
      final coordinator = makeCoordinator(
        settings: const AppSettings(briefingMorningMinute: 9 * 60),
      );
      addTearDown(coordinator.dispose);
      await createStacked(name: 'Meditate');
      final waterId = await createStacked(name: 'Water');
      await habits.checkIn(waterId, todayKey);

      await coordinator.rescheduleAll();

      final today = notifications.scheduled
          .where(
            (o) => o.payload.startsWith('briefing:') && o.dayKey == todayKey,
          )
          .single;
      expect(today.label, '1 habit due today');
    });

    test('briefing count excludes habits skipped today', () async {
      final coordinator = makeCoordinator(
        settings: const AppSettings(briefingMorningMinute: 9 * 60),
      );
      addTearDown(coordinator.dispose);
      await createStacked(name: 'Meditate');
      final waterId = await createStacked(name: 'Water');
      await habits.skipHabitDay(waterId, todayKey);

      await coordinator.rescheduleAll();

      final today = notifications.scheduled
          .where(
            (o) => o.payload.startsWith('briefing:') && o.dayKey == todayKey,
          )
          .single;
      expect(today.label, '1 habit due today');
    });

    test('no briefings without briefing minutes configured', () async {
      final coordinator = makeCoordinator();
      addTearDown(coordinator.dispose);
      await createStacked(name: 'Meditate');

      await coordinator.rescheduleAll();
      expect(
        notifications.scheduled.where((o) => o.payload.startsWith('briefing:')),
        isEmpty,
      );
    });
  });

  group('habit editor stacking picker', () {
    Widget wrap(Widget child) {
      return ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: M3ETheme(data: M3EThemeData.light(), child: child),
        ),
      );
    }

    testWidgets('editor stacking picker saves trigger habit and delay', (
      tester,
    ) async {
      final triggerId = await createStacked(name: 'Meditate');

      tester.view.physicalSize = const Size(420, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // Pump the form directly (the sheet's shrink-wrapped list does not
      // scroll under test); saving pops the root route, which is harmless
      // here because assertions read the repository afterwards.
      await tester.pumpWidget(wrap(const Scaffold(body: HabitEditorForm())));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.enterText(find.byType(M3ETextField).first, 'Water');

      // The build-kind form is taller than the sheet: scroll the editor's
      // own list to each stacking control. Finders are scoped to the form
      // because the habit list behind the sheet shows the same labels.
      final form = find.byType(HabitEditorForm);
      final verticalScroll = find
          .descendant(of: form, matching: find.byType(Scrollable))
          .first;
      // The editor's "Start from template" entry pushed the stacking
      // section just below the lazy-build threshold at this height, so
      // scroll to it first (same pattern as the Delay section below).
      await tester.scrollUntilVisible(
        find.text('After habit'),
        300,
        scrollable: verticalScroll,
      );
      final scrollState = tester.state<ScrollableState>(verticalScroll);
      scrollState.position.jumpTo(scrollState.position.pixels);
      await tester.pump();
      expect(find.text('After habit'), findsOneWidget);
      final triggerChip = find.descendant(
        of: form,
        matching: find.text('Meditate'),
      );
      await tester.scrollUntilVisible(
        triggerChip,
        300,
        scrollable: verticalScroll,
      );
      // Stop any ballistic fling left by scrollUntilVisible — otherwise the
      // list keeps moving and taps land where the chip used to be.
      scrollState.position.jumpTo(scrollState.position.pixels);
      await tester.pump();
      final chipHitArea = find.ancestor(
        of: triggerChip,
        matching: find.byType(ChipHitArea),
      );
      await tester.tapAt(tester.getCenter(chipHitArea));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // The delay section renders below the fold (and lazily builds) after
      // selection: scroll to its label first, stop the fling, then tap the
      // preset chip.
      await tester.scrollUntilVisible(
        find.text('Delay'),
        300,
        scrollable: verticalScroll,
      );
      scrollState.position.jumpTo(scrollState.position.pixels);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('15 min'));
      await tester.pump();

      final saveButton = find.descendant(
        of: form,
        matching: find.text('Add habit'),
      );
      await tester.scrollUntilVisible(
        saveButton,
        300,
        scrollable: verticalScroll,
      );
      await tester.tap(saveButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final all = await habits.getAll();
      final water = all.singleWhere((h) => h.name == 'Water');
      expect(water.stackAfterHabitId, triggerId);
      expect(water.stackDelayMinutes, 15);
      expect(water.kind, HabitKind.build);

      // Flush drift's zero-duration stream-close timers (same cleanup
      // pattern as quit_habits_ui_test) so no timer is left pending.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    });
  });
}
