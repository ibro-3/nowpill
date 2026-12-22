import 'dart:typed_data';
import 'dart:ui' show CheckedState, Tristate;

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/l10n/service_strings.dart';
import 'package:nowpill/core/motion/shape_morph.dart';
import 'package:nowpill/core/motion/shared_axis_switcher.dart';
import 'package:nowpill/core/theme/app_identity.dart';
import 'package:nowpill/core/theme/app_surfaces.dart';
import 'package:nowpill/core/widgets/app_icon_button.dart';
import 'package:nowpill/core/widgets/soul_illustration.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/export/backup_service.dart';
import 'package:nowpill/data/export/export_service.dart';
import 'package:nowpill/data/notifications/notification_service.dart';
import 'package:nowpill/data/notifications/stack_nudges.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/data/timers/timer_alerts.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/habit_timer_state.dart';
import 'package:nowpill/domain/insights_engine.dart';
import 'package:nowpill/features/habits/archived_habits_screen.dart';
import 'package:nowpill/features/habits/habit_editor_sheet.dart';
import 'package:nowpill/features/habits/widgets/habit_timer_sheet.dart';
import 'package:nowpill/features/habits/widgets/milestone_ceremony.dart';
import 'package:nowpill/features/planner/planner_sheet.dart';
import 'package:nowpill/features/runner/routine_runner_screen.dart';
import 'package:nowpill/features/selection/selection_action_bar.dart';
import 'package:nowpill/features/settings/settings_screen.dart';
import 'package:nowpill/features/stats/stats_providers.dart';
import 'package:nowpill/features/stats/widgets/mood_card.dart';
import 'package:nowpill/features/today/today_providers.dart';
import 'package:nowpill/features/today/widgets/day_timeline.dart';
import 'package:nowpill/features/today/widgets/day_wrap_up_sheet.dart';
import 'package:nowpill/features/today/widgets/today_progress_ring.dart';
import 'package:nowpill/l10n/generated/app_localizations.dart';
import 'package:nowpill/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// Swallows timer alert calls instead of touching the notification plugin.
class _QuietTimerAlerts implements TimerAlerts {
  @override
  Future<void> showRunning(HabitTimerState state, String habitName) async {}

  @override
  Future<void> scheduleTargetAlarm(
    HabitTimerState state,
    String habitName,
  ) async {}

  @override
  Future<void> cancel(int habitId) async {}
}

/// Records shown notifications instead of touching a platform plugin.
class _RecordingNotifications extends NotificationService {
  final List<(int id, String title, String body)> shown = [];

  @override
  Future<bool> showNow({
    required int id,
    required String title,
    required String body,
  }) async {
    shown.add((id, title, body));
    return true;
  }
}

/// Per-test nudge dedupe without SharedPreferences.
class _MemoryLedger implements NudgeLedger {
  final Map<int, String> _days = {};

  @override
  bool nudgedOn(int habitId, String dayKey) => _days[habitId] == dayKey;

  @override
  Future<void> markNudged(int habitId, String dayKey) async {
    _days[habitId] = dayKey;
  }
}

/// A [BackupService] whose picker returns in-memory bytes, so the restore
/// confirmation can be driven without native file dialogs.
class _FakeBackupService extends BackupService {
  _FakeBackupService(super.export);

  ({String name, Uint8List bytes})? picked;

  @override
  Future<({String name, Uint8List bytes})?> pickBackupFile() async => picked;
}

/// Screen-reader labels, tap targets, large-text layout, RTL smoke and
/// role-pair contrast on the primary tabs and the v1.0 Phase 1–2 surfaces.
void main() {
  final dbHolder = <dynamic>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'settings.onboardingComplete': true,
      'settings.motionMode': 'standard',
    });
  });

  Future<void> boot(WidgetTester tester) async {
    final db = createTestDatabase();
    dbHolder.add(db);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const NowPillApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    for (final db in dbHolder) {
      await (db as dynamic).close();
    }
    dbHolder.clear();
  }

  const tapTargetLink =
      'https://support.google.com/accessibility/android/answer/7101858';
  const minTarget48 = MinimumTapTargetGuideline(
    size: Size(48, 48),
    link: tapTargetLink,
  );

  /// Pumps one Phase 1–2 surface directly inside the app's theme stack.
  Widget surface(
    Widget child, {
    TextDirection direction = TextDirection.ltr,
    TextScaler textScaler = TextScaler.noScaling,
    Size size = const Size(420, 900),
    bool scroll = true,
    List<Override> overrides = const [],
  }) {
    return ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: MediaQuery(
          data: MediaQueryData(size: size, textScaler: textScaler),
          child: Directionality(
            textDirection: direction,
            child: M3ETheme(
              data: M3EThemeData.light(),
              child: Scaffold(
                body: scroll ? SingleChildScrollView(child: child) : child,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Habit habit(
    int id, {
    String? name,
    DateTime? reminder,
    bool timed = false,
    double? targetAmount,
    HealthMetric? healthMetric,
  }) => Habit(
    id: id,
    uuid: 'uuid-$id',
    updatedAt: DateTime(2026, 1, 1),
    name: name ?? 'Habit $id',
    iconKey: 'spark',
    color: 0xFF2DD4A8,
    scheduleType: HabitScheduleType.daily,
    reminderTime: reminder,
    freezeMode: FreezeMode.auto,
    kind: HabitKind.build,
    goalMode: GoalMode.atLeast,
    timed: timed,
    targetAmount: targetAmount,
    healthMetric: healthMetric,
    createdAt: DateTime(2026, 1, 1),
    sortOrder: 0,
  );

  testWidgets('primary controls are labeled and meet tap-target guidelines', (
    tester,
  ) async {
    // A compact phone has no navigation rail: the rail's expand/collapse
    // control is M3E-owned geometry (a 40dp face inside its 48dp slot), so
    // this assertion covers the shell surfaces the app lays out itself.
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await boot(tester);

    // The progress ring exposes its fraction as a semantics label.
    expect(find.bySemanticsLabel(RegExp(r'done today')), findsWidgets);
    // Icon-only app-bar actions carry their tooltip as a spoken label.
    expect(find.bySemanticsLabel('Search'), findsWidgets);
    expect(find.bySemanticsLabel('Settings'), findsWidgets);
    // M3 requires a 48x48dp minimum target on every platform.
    //
    // Today only: Habits and Stats host M3E connected button groups whose 40dp
    // segment height is package-owned geometry (configuring it to 48dp makes
    // the group overlap the next list item). The navigation rail's
    // expand/collapse control is package-owned in the same way.
    const guideline = MinimumTapTargetGuideline(
      size: Size(48, 48),
      link: 'https://support.google.com/accessibility/android/answer/7101858',
    );
    expect(tester, meetsGuideline(guideline));

    // The planner lives in the Habits overflow menu now.
    await tester.tap(find.text('Habits').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // The full guideline run above excludes Habits (M3E button-group
    // geometry), so the overflow action gets a targeted 48dp check here.
    final overflow = find.widgetWithIcon(AppIconButton, M3EIcons.more_vert);
    expect(overflow, findsOneWidget);
    final overflowSize = tester.getSize(overflow);
    expect(overflowSize.width, greaterThanOrEqualTo(48));
    expect(overflowSize.height, greaterThanOrEqualTo(48));
    await tester.tap(overflow);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.bySemanticsLabel('Planner'), findsWidgets);

    await cleanup(tester);
  });

  testWidgets('Chat fits 320dp at 2x text', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await boot(tester);

    await tester.tap(find.text('To me').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull, reason: 'Chat at 2x');
    await cleanup(tester);
  });

  testWidgets('primary tabs render without overflow at 2x text scale', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(() => tester.platformDispatcher.textScaleFactorTestValue = 1.0);
    await boot(tester);

    for (final tab in ['Today', 'Habits', 'Stats']) {
      await tester.tap(find.text(tab).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull, reason: 'overflow on $tab');
    }

    await cleanup(tester);
  });

  testWidgets('Today hero fits at 2x text on a 320dp phone', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(() => tester.platformDispatcher.textScaleFactorTestValue = 1.0);

    await boot(tester);

    expect(tester.takeException(), isNull, reason: 'Today hero overflowed');
    final ring = tester.widget<TodayProgressRing>(
      find.byType(TodayProgressRing),
    );
    // Stacked hero: the ring can never exceed half the available width.
    expect(ring.size, lessThanOrEqualTo(160));

    await cleanup(tester);
  });

  // --- v1.0 shell: 48dp targets and RTL ---------------------------------------

  testWidgets('Today, Habits and Stats render in RTL without overflow', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'settings.onboardingComplete': true,
      'settings.localeCode': 'ar',
      'settings.motionMode': 'standard',
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await boot(tester);

    expect(
      Directionality.of(tester.element(find.text('اليوم').first)),
      TextDirection.rtl,
    );
    for (final tab in ['العادات', 'الإحصائيات', 'اليوم']) {
      await tester.tap(find.text(tab).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull, reason: 'RTL overflow on $tab');
    }

    await cleanup(tester);
  });

  // --- Timeline sections ------------------------------------------------------

  testWidgets('timeline sections are labelled, 48dp and role-contrast safe', (
    tester,
  ) async {
    await tester.pumpWidget(
      surface(
        DayTimeline(
          sections: [
            TimelineSection(
              part: DayPart.morning,
              habits: [
                habit(1, name: 'Read', reminder: DateTime(2026, 1, 1, 8)),
                habit(2, name: 'Water', reminder: DateTime(2026, 1, 1, 9)),
              ],
            ),
            TimelineSection(
              part: DayPart.evening,
              habits: [
                habit(3, name: 'Stretch', reminder: DateTime(2026, 1, 1, 21)),
              ],
            ),
          ],
          onCheck: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    // Each day part is a header, and every check control names its habit.
    expect(find.bySemanticsLabel(RegExp('Morning')), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('Evening')), findsWidgets);
    expect(
      tester
          .getSemantics(find.text('Morning'))
          .getSemanticsData()
          .flagsCollection
          .isHeader,
      isTrue,
    );
    expect(find.bySemanticsLabel('Check in Read'), findsOneWidget);
    expect(find.bySemanticsLabel('Check in Stretch'), findsOneWidget);
    expect(tester, meetsGuideline(minTarget48));

    final scheme = M3ETheme.of(tester.element(find.byType(DayTimeline)))
        .colorScheme;
    // Section chip: its label sits on the secondary-container fill.
    final chipLabel = tester.widget<Text>(find.text('Morning'));
    final chipFill = tester.widget<M3EShapeContainer>(
      find
          .descendant(
            of: find.byKey(const Key('section-header-chip')),
            matching: find.byType(M3EShapeContainer),
          )
          .first,
    );
    expect(chipLabel.style!.color, scheme.onSecondaryContainer);
    expect(chipFill.color, scheme.secondaryContainer);
    expect(
      AppSurfaces.contrast(chipLabel.style!.color!, chipFill.color!),
      greaterThanOrEqualTo(4.5),
    );
    // The section count is small text on the page surface.
    final count = tester.widget<Text>(find.text('2'));
    expect(count.style!.color, scheme.onSurfaceVariant);
    expect(
      AppSurfaces.contrast(count.style!.color!, scheme.surface),
      greaterThanOrEqualTo(4.5),
    );
    // Habit rows keep their name on the filled card.
    final name = tester.widget<Text>(find.text('Read'));
    expect(
      AppSurfaces.contrast(name.style!.color!, scheme.surfaceContainerHighest),
      greaterThanOrEqualTo(4.5),
    );
  });

  testWidgets('timeline fits 320dp at 2x text in RTL', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      surface(
        direction: TextDirection.rtl,
        textScaler: const TextScaler.linear(2),
        size: const Size(320, 640),
        DayTimeline(
          sections: [
            TimelineSection(
              part: DayPart.morning,
              habits: [
                habit(
                  1,
                  name: 'A very long habit name that keeps going',
                  reminder: DateTime(2026, 1, 1, 8),
                ),
              ],
            ),
          ],
          onCheck: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);
    expect(find.text('Morning'), findsOneWidget);
  });

  // --- Evening wrap-up sheet --------------------------------------------------

  Future<void> pumpWrapUpOpener(
    WidgetTester tester, {
    double textScale = 1,
    Size size = const Size(420, 900),
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final db = createTestDatabase();
    dbHolder.add(db);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          // The ritual is wall-clock driven; opt in and inject the clock.
          wrapUpAutoShowProvider.overrideWithValue(true),
          ...overrides,
        ],
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: M3ETheme(
            data: M3EThemeData.light(),
            child: Builder(
              builder: (context) => Consumer(
                builder: (context, ref, _) => Scaffold(
                  body: Center(
                    child: M3EButton(
                      key: const ValueKey('open-wrap-up'),
                      onPressed: () => DayWrapUpSheet.maybeShow(
                        context,
                        ref,
                        clock: () => DateTime(2026, 6, 1, 21),
                      ),
                      label: const Text('open'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> openWrapUp(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('open-wrap-up')));
    await tester.pumpAndSettle();
  }

  testWidgets('wrap-up sheet is labelled, 48dp and role-contrast safe', (
    tester,
  ) async {
    await pumpWrapUpOpener(
      tester,
      overrides: [
        streakRisksProvider.overrideWithValue([
          const StreakRisk(
            habitId: 1,
            name: 'Meditate',
            currentStreak: 5,
            usualHour: 9,
            hoursOverdue: 3,
          ),
        ]),
      ],
    );
    await openWrapUp(tester);

    expect(find.text('Wrapping up the day'), findsOneWidget);
    expect(
      tester.getSemantics(find.byKey(const ValueKey('wrap-up-note'))).label,
      contains('One line about today'),
    );
    expect(find.bySemanticsLabel('Not now'), findsWidgets);
    expect(find.bySemanticsLabel('Save note'), findsWidgets);
    expect(tester, meetsGuideline(minTarget48));

    final scheme = M3ETheme.of(tester.element(find.text('Wrapping up the day')))
        .colorScheme;
    // Streak risk: on-tertiary-container text on its container fill.
    final risk = tester.widget<Text>(
      find.text('Meditate · 5-day streak at risk'),
    );
    final banner = tester.widget<Container>(
      find
          .ancestor(
            of: find.text('Meditate · 5-day streak at risk'),
            matching: find.byType(Container),
          )
          .first,
    );
    final fill = (banner.decoration! as BoxDecoration).color!;
    expect(risk.style!.color, scheme.onTertiaryContainer);
    expect(fill, scheme.tertiaryContainer);
    expect(
      AppSurfaces.contrast(risk.style!.color!, fill),
      greaterThanOrEqualTo(4.5),
    );

    await cleanup(tester);
  });

  testWidgets('wrap-up sheet fits 320dp at 2x text', (tester) async {
    await pumpWrapUpOpener(tester, textScale: 2, size: const Size(320, 800));
    await openWrapUp(tester);

    expect(find.text('Wrapping up the day'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // The note field and both actions stay present at the largest scale.
    expect(find.byKey(const ValueKey('wrap-up-note')), findsOneWidget);
    expect(find.byKey(const ValueKey('wrap-up-save')), findsOneWidget);
    expect(find.text('Not now'), findsOneWidget);
    await cleanup(tester);
  });

  // --- Milestone ceremony -----------------------------------------------------

  testWidgets('ceremony is a labelled modal with 48dp targets and role '
      'contrast', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      surface(
        scroll: false,
        MilestoneCeremony(days: 7, habitName: 'Meditate', onDismiss: () {}),
      ),
    );
    await tester.pump();

    expect(find.bySemanticsLabel('Done'), findsWidgets);
    expect(find.text('7 days of showing up'), findsOneWidget);
    expect(tester, meetsGuideline(minTarget48));

    final scheme = M3ETheme.of(tester.element(find.byType(MilestoneCeremony)))
        .colorScheme;
    final badge = tester.widget<MorphingShape>(find.byType(MorphingShape));
    // Badge endpoints: icon on the active fill, and on the resting fill during
    // the morph. Both are graphics, so 3:1 applies.
    expect(
      AppSurfaces.contrast(scheme.onPrimary, badge.activeColor),
      greaterThanOrEqualTo(3),
    );
    expect(
      AppSurfaces.contrast(scheme.onPrimaryContainer, badge.color),
      greaterThanOrEqualTo(3),
    );
    // Title and body are text on the filled card.
    final title = tester.widget<Text>(find.text('7 days of showing up'));
    expect(
      AppSurfaces.contrast(title.style!.color!, scheme.surfaceContainerHighest),
      greaterThanOrEqualTo(4.5),
    );
    final body = tester.widget<Text>(find.text('You and Meditate made this.'));
    expect(
      AppSurfaces.contrast(body.style!.color!, scheme.surfaceContainerHighest),
      greaterThanOrEqualTo(4.5),
    );

    // Let the bounded confetti timer fire, then dispose the tree.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('ceremony fits 320dp at 2x text', (tester) async {
    tester.view.physicalSize = const Size(320, 560);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(() => tester.platformDispatcher.textScaleFactorTestValue = 1);

    await tester.pumpWidget(
      surface(
        scroll: false,
        textScaler: const TextScaler.linear(2),
        size: const Size(320, 560),
        MilestoneCeremony(
          days: 365,
          habitName: 'A very long habit name',
          onDismiss: () {},
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('365 days of showing up'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  // --- Onboarding intent step -------------------------------------------------

  Future<void> openIntentStep(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const ValueKey('onboarding-next')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.ensureVisible(find.byKey(const ValueKey('onboarding-next')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('intent step is a labelled radio group with 48dp cards', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await boot(tester);
    await openIntentStep(tester);

    expect(find.text('What do you want more of?'), findsOneWidget);
    for (final label in ['Calm', 'Energy', 'Focus']) {
      expect(find.bySemanticsLabel(label), findsWidgets);
    }
    final calm = tester
        .getSemantics(find.byKey(const ValueKey('intent-calm')))
        .getSemanticsData();
    expect(calm.flagsCollection.isInMutuallyExclusiveGroup, isTrue);
    expect(calm.flagsCollection.isChecked, CheckedState.isFalse);

    await tester.tap(find.byKey(const ValueKey('intent-calm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('intent-calm')))
          .getSemanticsData()
          .flagsCollection
          .isChecked,
      CheckedState.isTrue,
    );

    expect(tester, meetsGuideline(minTarget48));

    final scheme = M3ETheme.of(
      tester.element(find.text('What do you want more of?')),
    ).colorScheme;
    final icon = tester.widget<Icon>(
      find
          .descendant(
            of: find.byKey(const ValueKey('intent-calm')),
            matching: find.byType(Icon),
          )
          .first,
    );
    // Intent icon is a graphic on the filled card.
    expect(
      AppSurfaces.contrast(icon.color!, scheme.surfaceContainerHighest),
      greaterThanOrEqualTo(3),
    );

    await cleanup(tester);
  });

  testWidgets('intent step fits 320dp at 2x text', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(() => tester.platformDispatcher.textScaleFactorTestValue = 1);
    await boot(tester);
    await openIntentStep(tester);

    await tester.ensureVisible(find.byKey(const ValueKey('intent-focus')));
    await tester.pump();
    expect(find.byKey(const ValueKey('intent-focus')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  // --- Empty states -----------------------------------------------------------

  testWidgets('empty states exclude their illustration and keep the copy', (
    tester,
  ) async {
    await boot(tester);

    // Today points at the Habits tab instead of duplicating its create action.
    expect(find.textContaining('Nothing due today'), findsOneWidget);

    await tester.tap(find.text('Habits').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('A place for what matters'), findsOneWidget);
    expect(
      find.text('Your habits will live here. Tap + to add your first one.'),
      findsOneWidget,
    );
    expect(find.byType(SoulIllustration), findsOneWidget);
    // Decoration only: no semantics, no pointers.
    expect(
      find.descendant(
        of: find.byType(SoulIllustration),
        matching: find.byType(ExcludeSemantics),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(SoulIllustration),
        matching: find.byType(IgnorePointer),
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Stats').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.text(
        'No activity yet. Check off a habit and your stats will grow here.',
      ),
      findsOneWidget,
    );
    expect(find.byType(SoulIllustration), findsOneWidget);

    await cleanup(tester);
  });

  testWidgets('empty states fit 320dp at 2x text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(() => tester.platformDispatcher.textScaleFactorTestValue = 1);
    await boot(tester);

    await tester.tap(find.text('Habits').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull, reason: 'Habits empty state');

    await tester.tap(find.text('Stats').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull, reason: 'Stats empty state');

    await cleanup(tester);
  });

  // --- Shared-axis transition -------------------------------------------------

  Widget axisHost(Widget child, {TextDirection direction = TextDirection.ltr}) {
    return ProviderScope(
      child: MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: Directionality(
          textDirection: direction,
          child: M3ETheme(
            data: M3EThemeData.light(),
            child: Scaffold(body: Center(child: child)),
          ),
        ),
      ),
    );
  }

  SharedAxisSwitcher axisSwitcher(
    int index, {
    SharedAxisAxis axis = SharedAxisAxis.x,
  }) {
    return SharedAxisSwitcher(
      switchKey: index,
      index: index,
      axis: axis,
      child: Semantics(
        label: 'destination-$index',
        child: const SizedBox(width: 240, height: 160),
      ),
    );
  }

  testWidgets('shared-axis keeps semantics visible mid-transition', (
    tester,
  ) async {
    await tester.pumpWidget(axisHost(axisSwitcher(0)));
    await tester.pump();
    await tester.pumpWidget(axisHost(axisSwitcher(1)));
    await tester.pump(const Duration(milliseconds: 16));

    final opacity = tester.widget<Opacity>(
      find.descendant(
        of: find.byType(SharedAxisSwitcher),
        matching: find.byType(Opacity),
      ),
    );
    expect(opacity.alwaysIncludeSemantics, isTrue);
    expect(find.bySemanticsLabel('destination-1'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1200));
  });

  testWidgets('shared-axis enters from the trailing edge and mirrors in RTL', (
    tester,
  ) async {
    double translationX() => tester
        .widget<Transform>(
          find.descendant(
            of: find.byType(SharedAxisSwitcher),
            matching: find.byType(Transform),
          ),
        )
        .transform
        .storage[12];

    Future<double> forwardDx(TextDirection direction) async {
      await tester.pumpWidget(axisHost(axisSwitcher(0), direction: direction));
      await tester.pump();
      await tester.pumpWidget(axisHost(axisSwitcher(1), direction: direction));
      await tester.pump(const Duration(milliseconds: 16));
      final dx = translationX();
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      return dx;
    }

    // Forward enters from the right in LTR and from the left in RTL.
    expect(await forwardDx(TextDirection.ltr), greaterThan(0));
    expect(await forwardDx(TextDirection.rtl), lessThan(0));
  });

  group('v0.60 surfaces', () {
    Future<void> pumpAt2x(
      WidgetTester tester,
      Widget child, {
      List<Override> overrides = const [],
      bool scroll = true,
    }) async {
      await tester.pumpWidget(
        surface(
          child,
          overrides: overrides,
          size: const Size(320, 800),
          textScaler: const TextScaler.linear(2),
          scroll: scroll,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('selection action bar is labelled and 48dp at 2x', (
      tester,
    ) async {
      await pumpAt2x(
        tester,
        SelectionActionBar(
          count: 2,
          primaryLabel: 'Check in',
          icon: Icons.check,
          onPrimary: () {},
          onDelete: () {},
          onClear: () {},
          onArchive: () {},
          onMove: () {},
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.bySemanticsLabel(RegExp('Check in')), findsWidgets);
      await cleanup(tester);
    });

    testWidgets('planner sheet fits 320dp at 2x text', (tester) async {
      final db = createTestDatabase();
      dbHolder.add(db);
      await pumpAt2x(
        tester,
        const PlannerSheet(),
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        scroll: false,
      );
      expect(tester.takeException(), isNull);
      await cleanup(tester);
    });

    testWidgets('archived habits manager fits 320dp at 2x text', (
      tester,
    ) async {
      final db = createTestDatabase();
      dbHolder.add(db);
      final habits = HabitRepository(db);
      final id = await habits.create(name: 'Old habit', color: 0xFF2DD4A8);
      await habits.archive(id);
      await pumpAt2x(
        tester,
        const ArchivedHabitsScreen(),
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        scroll: false,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Old habit'), findsOneWidget);
      await cleanup(tester);
    });

    testWidgets('routine runner fits 320dp at 2x text', (tester) async {
      final db = createTestDatabase();
      dbHolder.add(db);
      final habits = HabitRepository(db);
      final routine = await habits.createRoutine('Morning', 0xFF2DD4A8);
      for (final name in ['One', 'Two']) {
        final id = await habits.create(name: name, color: 0xFF2DD4A8);
        await habits.setHabitRoutine(id, routine);
      }
      await pumpAt2x(
        tester,
        RoutineRunnerScreen(routineId: routine),
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        scroll: false,
      );
      expect(tester.takeException(), isNull);
      await cleanup(tester);
    });
  });

  // --- v0.70 surfaces --------------------------------------------------------

  group('v0.70 surfaces', () {
    /// Pumps one surface at a compact width with large text.
    Future<void> pump(
      WidgetTester tester,
      Widget child, {
      Size size = const Size(320, 800),
      double textScale = 2,
      TextDirection direction = TextDirection.ltr,
      List<Override> overrides = const [],
    }) async {
      await tester.pumpWidget(
        surface(
          child,
          size: size,
          textScaler: TextScaler.linear(textScale),
          direction: direction,
          overrides: overrides,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    Habit timedHabit({int id = 1, String name = 'Focus'}) =>
        habit(id, name: name, timed: true, targetAmount: 10);

    List<Override> timerOverrides(AppDatabase db) => [
      appDatabaseProvider.overrideWithValue(db),
      timerAlertsProvider.overrideWithValue(_QuietTimerAlerts()),
    ];

    testWidgets('timer sheet is labelled, 48dp and fits 320dp at 2x', (
      tester,
    ) async {
      final db = createTestDatabase();
      dbHolder.add(db);
      var now = DateTime(2026, 1, 1, 9);
      await pump(
        tester,
        HabitTimerSheet(habit: timedHabit(), clock: () => now),
        size: const Size(320, 640),
        overrides: timerOverrides(db),
      );

      // The ring is one node: what it is, and how much time is left.
      final ring = tester
          .getSemantics(find.bySemanticsLabel('Focus timer'))
          .getSemanticsData();
      expect(ring.value, '10:00');
      expect(tester, meetsGuideline(minTarget48));

      await tester.tap(find.byKey(const ValueKey('timer-start')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Pause/resume is an icon-only control: its tooltip is the label.
      expect(find.bySemanticsLabel('Pause timer'), findsOneWidget);
      expect(tester, meetsGuideline(minTarget48));

      // Finishing early asks first; the question is labelled and 48dp too.
      now = now.add(const Duration(minutes: 3));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byKey(const ValueKey('timer-finish')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Finish early?'), findsOneWidget);
      expect(find.text('Log 3 minutes?'), findsOneWidget);
      expect(find.bySemanticsLabel('Cancel'), findsWidgets);
      expect(find.bySemanticsLabel('Finish'), findsWidgets);
      expect(tester, meetsGuideline(minTarget48));

      // Cancelling keeps the session running (the sheet stays).
      await tester.tap(find.byKey(const ValueKey('timer-cancel')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(HabitTimerSheet), findsOneWidget);
      expect(find.bySemanticsLabel('Pause timer'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await cleanup(tester);
    });

    testWidgets('timer sheet mirrors in RTL without overflow', (tester) async {
      final db = createTestDatabase();
      dbHolder.add(db);
      await pump(
        tester,
        HabitTimerSheet(
          habit: timedHabit(name: 'A very long habit name'),
          clock: () => DateTime(2026, 1, 1, 9),
        ),
        size: const Size(320, 640),
        direction: TextDirection.rtl,
        overrides: timerOverrides(db),
      );

      expect(
        Directionality.of(tester.element(find.byType(HabitTimerSheet))),
        TextDirection.rtl,
      );
      expect(tester.takeException(), isNull);
      await cleanup(tester);
    });

    MoodInsight moodInsight({int weeks = 30, bool overcomplete = false}) =>
        MoodInsight(
          days: 30,
          average: 3.2,
          buckets: [
            MoodBucketStat(
              minMood: 1,
              maxMood: 2,
              days: 10,
              // Check-ins on unscheduled days can push done past due.
              done: overcomplete ? 15 : 5,
              due: 10,
            ),
            const MoodBucketStat(
              minMood: 3,
              maxMood: 3,
              days: 10,
              done: 8,
              due: 10,
            ),
            const MoodBucketStat(
              minMood: 4,
              maxMood: 5,
              days: 10,
              done: 9,
              due: 10,
            ),
          ],
          trend: [
            for (var i = 0; i < weeks; i++)
              (
                weekStart: formatDate(
                  DateTime(2026, 1, 5).add(Duration(days: 7 * i)),
                ),
                average: 3.0,
              ),
          ],
        );

    testWidgets('mood card is labelled and fits 320dp at 2x', (tester) async {
      await pump(
        tester,
        const MoodCard(),
        overrides: [moodInsightProvider.overrideWithValue(moodInsight())],
      );

      // Each band is one node carrying its label and the numbers behind it.
      expect(find.byKey(const ValueKey('mood-trend')), findsOneWidget);
      expect(
        find.bySemanticsLabel('Low mood (1-2): 50% (5/10)'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Okay mood (3): 80% (8/10)'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Good mood (4-5): 90% (9/10)'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('mood card clamps an over-complete band bar but keeps the %', (
      tester,
    ) async {
      await pump(
        tester,
        const MoodCard(),
        overrides: [
          moodInsightProvider.overrideWithValue(
            moodInsight(overcomplete: true),
          ),
        ],
      );

      // 15 done over 10 due is 150%: the number stays honest...
      expect(find.text('150%'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Low mood (1-2): 150% (15/10)'),
        findsOneWidget,
      );
      // ...while the fill bar cannot grow past its track.
      final track = tester.getSize(
        find.byKey(const ValueKey('mood-band-track-1')),
      );
      final fill = tester.getSize(
        find.byKey(const ValueKey('mood-band-fill-1')),
      );
      expect(fill.width, lessThanOrEqualTo(track.width));
      expect(tester.takeException(), isNull);
    });

    testWidgets('mood card mirrors in RTL', (tester) async {
      await pump(
        tester,
        const MoodCard(),
        direction: TextDirection.rtl,
        overrides: [moodInsightProvider.overrideWithValue(moodInsight())],
      );

      expect(
        Directionality.of(tester.element(find.byType(MoodCard))),
        TextDirection.rtl,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'habit editor health rows and timed switch are labelled at 2x',
      (tester) async {
        final db = createTestDatabase();
        dbHolder.add(db);
        await pump(
          tester,
          HabitEditorForm(
            habit: habit(
              1,
              name: 'Sleep',
              targetAmount: 8,
              timed: true,
              healthMetric: HealthMetric.sleep,
            ),
          ),
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );

        await tester.ensureVisible(find.byKey(const ValueKey('timed-goal')));
        await tester.pump();
        final timed = tester
            .getSemantics(find.byKey(const ValueKey('timed-goal')))
            .getSemanticsData();
        // One merged node: label, hint and toggle state together.
        expect(timed.label, contains('Timed goal'));
        expect(timed.flagsCollection.isToggled, Tristate.isTrue);

        await tester.ensureVisible(find.text('Sleep (hours)'));
        await tester.pump();
        // The v0.70 metric rows are all offered, and the chosen one is a
        // checked filter chip with its own label.
        for (final label in [
          'Sleep (hours)',
          'Workout (minutes)',
          'Distance (km)',
        ]) {
          expect(find.text(label), findsOneWidget, reason: label);
        }
        expect(
          tester
              .getSemantics(find.text('Sleep (hours)'))
              .getSemanticsData()
              .flagsCollection
              .isChecked,
          CheckedState.isTrue,
        );
        expect(tester.takeException(), isNull);
        await cleanup(tester);
      },
    );

    testWidgets('zip restore confirm is labelled and 48dp at 320dp 2x', (
      tester,
    ) async {
      final db = createTestDatabase();
      dbHolder.add(db);
      await HabitRepository(db).create(name: 'Kept', color: 0xFF2DD4A8);
      final json = await ExportService(db).exportToString();
      final zip = ZipEncoder().encodeBytes(
        Archive()..addFile(ArchiveFile.string('backup.json', json)),
      );
      final backup = _FakeBackupService(ExportService(db))
        ..picked = (name: 'nowpill-backup.zip', bytes: zip);

      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            backupServiceProvider.overrideWith((ref) async => backup),
          ],
          child: MaterialApp(
            localizationsDelegates: testLocalizationsDelegates,
            supportedLocales: testSupportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: M3ETheme(
              data: M3EThemeData.light(),
              child: const SettingsScreen(),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.scrollUntilVisible(find.text('Import'), 300);
      await tester.ensureVisible(find.text('Import'));
      await tester.pump();
      await tester.tap(find.text('Import'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // A zip goes through the same replace-all confirmation as JSON, with
      // the envelope's counts summarized first.
      expect(find.text('Replace all data?'), findsOneWidget);
      expect(find.textContaining('1 habits'), findsOneWidget);
      expect(find.bySemanticsLabel('Cancel'), findsWidgets);
      expect(find.bySemanticsLabel('Replace'), findsWidgets);
      for (final key in ['import-cancel', 'import-confirm']) {
        final target = tester.getSize(find.byKey(ValueKey(key)));
        expect(target.width, greaterThanOrEqualTo(48), reason: '$key width');
        expect(target.height, greaterThanOrEqualTo(48), reason: '$key height');
      }
      expect(tester.takeException(), isNull);
      await cleanup(tester);
    });

    testWidgets('stack nudge names both habits in every shipped locale', (
      tester,
    ) async {
      final db = createTestDatabase();
      dbHolder.add(db);
      final habits = HabitRepository(db);
      final now = DateTime(2026, 1, 5, 9);
      final anchor = await habits.create(
        name: 'Meditate',
        color: 1,
        reminderTime: DateTime(2026, 1, 5, 9),
      );
      final child = await habits.create(
        name: 'Journal',
        color: 1,
        reminderTime: DateTime(2026, 1, 5, 9),
        stackedAfterUuid: (await habits.getById(anchor))!.uuid,
      );
      await habits.checkIn(anchor, formatDate(now));
      addTearDown(
        () => ServiceStrings.updateFrom(
          lookupAppLocalizations(const Locale('en')),
        ),
      );

      String? englishBody;
      for (final code in ['en', 'es', 'pt', 'ar']) {
        final l10n = lookupAppLocalizations(Locale(code));
        ServiceStrings.updateFrom(l10n);
        final notifications = _RecordingNotifications();
        await runStackNudges(
          habits: habits,
          notifications: notifications,
          ledger: _MemoryLedger(),
          now: now,
        );

        final (id, title, body) = notifications.shown.single;
        expect(id, stackNudgeNotificationId(child));
        // The announcement is the locale's ARB text, not a hard-coded
        // English sentence: it names the finished anchor and the next habit.
        expect(title, l10n.stackNudgeTitle);
        expect(body, l10n.stackNudgeBody('Meditate', 'Journal'));
        if (code == 'en') {
          englishBody = body;
        } else {
          expect(
            body,
            isNot(englishBody),
            reason: '$code falls back to English',
          );
        }
      }
      await cleanup(tester);
    });
  });
}
