import 'package:drift/drift.dart' show Value;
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

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// Records scheduling calls by notification id (same-id reschedules replace,
/// mirroring the OS plugin) instead of touching a platform plugin.
class RecordingNotificationService extends NotificationService {
  RecordingNotificationService() : super();

  final Map<int, ReminderOccurrence> byId = {};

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
    var slot = 0;
    for (final occ in occurrences) {
      byId[idFor(occ, slot)] = occ;
      slot++;
    }
  }
}

/// Task 7: habit-stacking reminders and morning/evening briefings.
void main() {
  late AppDatabase db;
  late HabitRepository habits;
  late RecordingNotificationService notifications;

  // Mon 2026-11-23 08:00 — the fixed coordinator clock.
  final now = DateTime(2026, 11, 23, 8);
  final todayKey = formatDate(now);

  ReminderCoordinator makeCoordinator({AppSettings? settings}) {
    return ReminderCoordinator(
      habits: habits,
      notifications: notifications,
      clock: () => now,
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
      final scrollState = tester.state<ScrollableState>(verticalScroll);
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
