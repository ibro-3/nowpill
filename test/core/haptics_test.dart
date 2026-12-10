import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/platform/haptics.dart';
import 'package:nowpill/core/settings/app_settings.dart';
import 'package:nowpill/core/settings/app_settings_provider.dart';
import 'package:nowpill/core/widgets/check_pill.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/features/habits/widgets/milestone_ceremony.dart';
import 'package:nowpill/features/runner/routine_runner_screen.dart';
import 'package:nowpill/features/runner/widgets/habit_timer_card.dart';
import 'package:nowpill/features/today/today_screen.dart';
import 'package:nowpill/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// Records the semantic cues it receives, in order, so tests can assert the
/// choreography without a vibrator.
class RecordingHaptics implements Haptics {
  final List<String> calls = [];

  @override
  void selection() => calls.add('selection');

  @override
  void light() => calls.add('light');

  @override
  void medium() => calls.add('medium');

  @override
  void heavy() => calls.add('heavy');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  /// Settings-driven container with the recording fake at the platform seam.
  ProviderContainer containerWith(
    RecordingHaptics fake, {
    AppSettings settings = const AppSettings(),
  }) {
    final container = ProviderContainer(
      overrides: [
        systemHapticsProvider.overrideWithValue(fake),
        currentSettingsProvider.overrideWithValue(settings),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  /// Pumps a widget with the recording fake injected.
  Widget wrap(
    Widget child, {
    RecordingHaptics? haptics,
    AppSettings settings = const AppSettings(),
    List<Override> overrides = const [],
  }) {
    return ProviderScope(
      overrides: [
        currentSettingsProvider.overrideWithValue(settings),
        if (haptics != null) systemHapticsProvider.overrideWithValue(haptics),
        ...overrides,
      ],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: M3ETheme(
          data: M3EThemeData.light(),
          child: Scaffold(body: child),
        ),
      ),
    );
  }

  group('SystemHaptics', () {
    testWidgets('each cue sends the matching platform haptic', (tester) async {
      final sent = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          sent.add(call.arguments as String);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      const haptics = SystemHaptics();
      haptics.selection();
      haptics.light();
      haptics.medium();
      haptics.heavy();
      await tester.pump();
      await tester.pump();

      expect(sent, [
        'HapticFeedbackType.selectionClick',
        'HapticFeedbackType.lightImpact',
        'HapticFeedbackType.mediumImpact',
        'HapticFeedbackType.heavyImpact',
      ]);
    });

    testWidgets('is a silent no-op where the platform has no haptics', (
      tester,
    ) async {
      // No handler: flutter_test answers like a platform without a vibrator.
      const haptics = SystemHaptics();
      haptics.selection();
      haptics.light();
      haptics.medium();
      haptics.heavy();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('hapticsProvider', () {
    test('the default implementation is the system haptics', () {
      final container = ProviderContainer(
        overrides: [
          currentSettingsProvider.overrideWithValue(const AppSettings()),
        ],
      );
      addTearDown(container.dispose);
      expect(container.read(hapticsProvider), isA<SystemHaptics>());
    });

    test('enabled settings forward every cue to the platform', () {
      final fake = RecordingHaptics();
      final haptics = containerWith(fake).read(hapticsProvider);
      haptics.selection();
      haptics.light();
      haptics.medium();
      haptics.heavy();
      expect(fake.calls, ['selection', 'light', 'medium', 'heavy']);
    });

    test('disabled settings suppress every cue', () {
      final fake = RecordingHaptics();
      final haptics = containerWith(
        fake,
        settings: const AppSettings(hapticsEnabled: false),
      ).read(hapticsProvider);
      haptics.selection();
      haptics.light();
      haptics.medium();
      haptics.heavy();
      expect(fake.calls, isEmpty);
    });

    test('the motion preference does not affect haptics', () {
      for (final mode in AppMotionMode.values) {
        for (final enabled in [true, false]) {
          final fake = RecordingHaptics();
          final haptics = containerWith(
            fake,
            settings: AppSettings(motionMode: mode, hapticsEnabled: enabled),
          ).read(hapticsProvider);
          haptics.light();
          expect(
            fake.calls,
            enabled ? ['light'] : isEmpty,
            reason:
                'motion ${mode.name} must not gate haptics '
                '(hapticsEnabled: $enabled)',
          );
        }
      }
    });
  });

  group('AppSettings.hapticsEnabled', () {
    test('defaults to true', () {
      expect(const AppSettings().hapticsEnabled, isTrue);
    });

    test('copyWith toggles it without disturbing other fields', () {
      const settings = AppSettings(
        themeMode: AppThemeMode.dark,
        motionMode: AppMotionMode.standard,
      );

      final off = settings.copyWith(hapticsEnabled: false);
      expect(off.hapticsEnabled, isFalse);
      expect(off.themeMode, AppThemeMode.dark);
      expect(off.motionMode, AppMotionMode.standard);

      expect(settings.copyWith().hapticsEnabled, isTrue);
    });

    test('clearing open-ended fields keeps the haptics preference', () {
      const settings = AppSettings(
        hapticsEnabled: false,
        defaultReminderMinutes: 540,
        localeCode: 'es',
        syncFolderHandle: '/tmp/sync',
      );
      expect(settings.clearDefaultReminder().hapticsEnabled, isFalse);
      expect(settings.clearLocale().hapticsEnabled, isFalse);
      expect(settings.clearSyncFolder().hapticsEnabled, isFalse);
    });

    test('equality and hashCode include it', () {
      const on = AppSettings();
      const off = AppSettings(hapticsEnabled: false);

      expect(on, isNot(off));
      expect(on.hashCode, isNot(off.hashCode));
      expect(on, const AppSettings());
    });

    test('persists and reloads through shared preferences', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(appSettingsProvider.future);
      expect(container.read(currentSettingsProvider).hapticsEnabled, isTrue);

      container.read(appSettingsProvider.notifier).setHapticsEnabled(false);
      expect(container.read(currentSettingsProvider).hapticsEnabled, isFalse);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('settings.hapticsEnabled'), isFalse);

      final reloaded = ProviderContainer();
      addTearDown(reloaded.dispose);
      await reloaded.read(appSettingsProvider.future);
      expect(reloaded.read(currentSettingsProvider).hapticsEnabled, isFalse);
    });

    test('an explicitly stored value wins over the default', () async {
      SharedPreferences.setMockInitialValues({
        'settings.hapticsEnabled': false,
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(appSettingsProvider.future);
      expect(container.read(currentSettingsProvider).hapticsEnabled, isFalse);
    });
  });

  group('call sites', () {
    testWidgets('CheckPill cues light on check-in and selection on undo', (
      tester,
    ) async {
      final fake = RecordingHaptics();
      var checked = false;
      await tester.pumpWidget(
        wrap(
          StatefulBuilder(
            builder: (context, setState) => Center(
              child: CheckPill(
                checked: checked,
                semanticLabel: 'haptic-pill',
                onChanged: (v) => setState(() => checked = v),
              ),
            ),
          ),
          haptics: fake,
        ),
      );
      await tester.pump();

      await tester.tap(find.bySemanticsLabel('haptic-pill'));
      await tester.pump(const Duration(milliseconds: 600));
      expect(fake.calls, ['light']);

      await tester.tap(find.bySemanticsLabel('haptic-pill'));
      await tester.pump(const Duration(milliseconds: 600));
      expect(fake.calls, ['light', 'selection']);
    });

    testWidgets('the disabled setting silences CheckPill', (tester) async {
      final fake = RecordingHaptics();
      await tester.pumpWidget(
        wrap(
          CheckPill(checked: false, onChanged: (_) {}),
          haptics: fake,
          settings: const AppSettings(hapticsEnabled: false),
        ),
      );
      await tester.pump();

      await tester.tap(find.byType(CheckPill));
      await tester.pump(const Duration(milliseconds: 600));
      expect(fake.calls, isEmpty);
    });

    testWidgets('the milestone ceremony cues heavy exactly once', (
      tester,
    ) async {
      final fake = RecordingHaptics();
      await tester.pumpWidget(
        wrap(
          MilestoneCeremony(days: 7, habitName: 'Meditate', onDismiss: () {}),
          haptics: fake,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(fake.calls, ['heavy']);

      // Dispose before the confetti's bounded timer can outlive the test.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('finishing the day on Today cues medium', (tester) async {
      final db = createTestDatabase();
      final habits = HabitRepository(db);
      await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
      await habits.create(name: 'Read', color: 0xFF5B8DEF);
      final fake = RecordingHaptics();

      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            systemHapticsProvider.overrideWithValue(fake),
            currentSettingsProvider.overrideWithValue(const AppSettings()),
          ],
          child: MaterialApp(
            theme: ThemeData(useMaterial3: true),
            localizationsDelegates: testLocalizationsDelegates,
            supportedLocales: testSupportedLocales,
            home: M3ETheme(
              data: M3EThemeData.light(),
              child: const TodayScreen(),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.bySemanticsLabel('Check in Meditate').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(fake.calls, contains('light'));
      expect(fake.calls, isNot(contains('medium')));

      await tester.tap(find.bySemanticsLabel('Check in Read').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(fake.calls.where((c) => c == 'medium'), hasLength(1));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await db.close();
    });

    testWidgets('confirming a relapse cues medium', (tester) async {
      final db = createTestDatabase();
      await HabitRepository(db)
          .create(name: 'Smoke', color: 0xFFFF6B5E, kind: HabitKind.quit);
      final fake = RecordingHaptics();

      // Tall enough that the Quit section is laid out (the dashboard list is
      // lazy even though its children are a fixed list).
      tester.view.physicalSize = const Size(420, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            systemHapticsProvider.overrideWithValue(fake),
            currentSettingsProvider.overrideWithValue(const AppSettings()),
          ],
          child: MaterialApp(
            theme: ThemeData(useMaterial3: true),
            localizationsDelegates: testLocalizationsDelegates,
            supportedLocales: testSupportedLocales,
            home: M3ETheme(
              data: M3EThemeData.light(),
              child: const TodayScreen(),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Smoke'), findsOneWidget);
      await tester.tap(find.byIcon(M3EIcons.error));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(fake.calls, isEmpty);

      await tester.tap(find.byKey(const ValueKey('relapse-confirm')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(fake.calls, ['medium']);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await db.close();
    });

    testWidgets('switching tabs in the shell cues selection', (tester) async {
      SharedPreferences.setMockInitialValues({
        'settings.onboardingComplete': true,
        // Keep the evening ritual from covering the navigation bar.
        'settings.wrapUpEnabled': false,
      });
      final db = createTestDatabase();
      final fake = RecordingHaptics();

      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            systemHapticsProvider.overrideWithValue(fake),
          ],
          child: const NowPillApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      final bar = find.byType(M3ENavigationBar);
      expect(bar, findsOneWidget);
      await tester.tap(find.descendant(of: bar, matching: find.text('Habits')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(fake.calls, ['selection']);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await db.close();
    });

    /// One-habit routine plus the database it lives in.
    Future<(AppDatabase, int)> runnerFixture() async {
      final db = createTestDatabase();
      final habits = HabitRepository(db);
      final routineId = await habits.createRoutine('Morning', 0xFF2DD4A8);
      final meditate = await habits.create(
        name: 'Meditate',
        color: 0xFF2DD4A8,
      );
      await habits.setHabitRoutine(meditate, routineId);
      return (db, routineId);
    }

    Future<void> pumpRunner(
      WidgetTester tester,
      RecordingHaptics fake, {
      required AppDatabase db,
      required int routineId,
      bool hapticsEnabled = true,
    }) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        wrap(
          RoutineRunnerScreen(routineId: routineId),
          haptics: fake,
          settings: AppSettings(hapticsEnabled: hapticsEnabled),
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('a runner check-in cues light', (tester) async {
      final (db, routineId) = await runnerFixture();
      final fake = RecordingHaptics();

      await pumpRunner(tester, fake, db: db, routineId: routineId);
      await tester.tap(find.text('Done').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(fake.calls, ['light']);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await db.close();
    });

    testWidgets('the disabled setting silences a runner check-in', (
      tester,
    ) async {
      final (db, routineId) = await runnerFixture();
      final fake = RecordingHaptics();

      await pumpRunner(
        tester,
        fake,
        db: db,
        routineId: routineId,
        hapticsEnabled: false,
      );
      await tester.tap(find.text('Done').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(fake.calls, isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await db.close();
    });

    Future<void> pumpTimerCard(
      WidgetTester tester,
      RecordingHaptics fake, {
      bool hapticsEnabled = true,
    }) async {
      tester.view.physicalSize = const Size(800, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        wrap(
          const SingleChildScrollView(child: HabitTimerCard()),
          haptics: fake,
          settings: AppSettings(hapticsEnabled: hapticsEnabled),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Focus timer').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('a finished countdown cues light', (tester) async {
      final fake = RecordingHaptics();

      await pumpTimerCard(tester, fake);
      await tester.tap(find.byIcon(M3EIcons.play_arrow));
      await tester.pump();
      await tester.pump(const Duration(minutes: 10));

      expect(fake.calls, ['light']);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('the disabled setting silences the timer', (tester) async {
      final fake = RecordingHaptics();

      await pumpTimerCard(tester, fake, hapticsEnabled: false);
      await tester.tap(find.byIcon(M3EIcons.play_arrow));
      await tester.pump();
      await tester.pump(const Duration(minutes: 10));

      expect(fake.calls, isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('a finished pomodoro focus cues medium', (tester) async {
      final fake = RecordingHaptics();

      await pumpTimerCard(tester, fake);
      await tester.tap(find.text('Pomodoro').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byIcon(M3EIcons.play_arrow));
      await tester.pump();
      await tester.pump(const Duration(minutes: 25));

      expect(fake.calls, ['medium']);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
