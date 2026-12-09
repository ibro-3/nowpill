import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/chat_repository.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/insights_engine.dart';
import 'package:nowpill/features/stats/stats_providers.dart';
import 'package:nowpill/features/today/today_providers.dart';
import 'package:nowpill/features/today/today_screen.dart';
import 'package:nowpill/features/today/widgets/day_wrap_up_sheet.dart';
import 'package:nowpill/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// The evening wrap-up is gated by the clock, a once-per-day shared-preferences
/// key, and the opt-out setting. These tests inject the clock, seed the prefs
/// and drive the sheet through its public `maybeShow` entry point.
void main() {
  late AppDatabase db;

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'settings.onboardingComplete': true,
    });
    db = createTestDatabase();
  });

  Widget wrap({
    required Widget Function(BuildContext context, WidgetRef ref) builder,
    List<Override> overrides = const [],
    double textScale = 1,
  }) {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        // The ritual is wall-clock driven; unrelated widget tests keep it off
        // by default. These tests opt in explicitly.
        wrapUpAutoShowProvider.overrideWithValue(true),
        ...overrides,
      ],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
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
            builder: (context) =>
                Consumer(builder: (context, ref, _) => builder(context, ref)),
          ),
        ),
      ),
    );
  }

  Future<void> pumpOpener(
    WidgetTester tester, {
    required DateTime now,
    List<Override> overrides = const [],
    double textScale = 1,
    Size size = const Size(420, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrap(
        overrides: overrides,
        textScale: textScale,
        builder: (context, ref) => Scaffold(
          body: Center(
            child: M3EButton(
              key: const ValueKey('open-wrap-up'),
              onPressed: () =>
                  DayWrapUpSheet.maybeShow(context, ref, clock: () => now),
              label: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('open-wrap-up')));
    await tester.pumpAndSettle();
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();
  }

  testWidgets('before 20:00 nothing shows', (tester) async {
    await pumpOpener(tester, now: DateTime(2026, 6, 1, 19, 59));
    await open(tester);

    expect(find.text('Wrapping up the day'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('wrapUpLastShown'), isNull);
    await cleanup(tester);
  });

  testWidgets('after 20:00 it shows once and not again the same day', (
    tester,
  ) async {
    await pumpOpener(tester, now: DateTime(2026, 6, 1, 20, 5));
    await open(tester);
    expect(find.text('Wrapping up the day'), findsOneWidget);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.text('Wrapping up the day'), findsNothing);

    await open(tester);
    expect(find.text('Wrapping up the day'), findsNothing);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('wrapUpLastShown'), '2026-06-01');
    await cleanup(tester);
  });

  testWidgets('a note saved from the wrap-up lands in the chat stream', (
    tester,
  ) async {
    await pumpOpener(tester, now: DateTime(2026, 6, 1, 21));
    await open(tester);

    await tester.enterText(find.byType(M3ETextField), 'A calm day.');
    await tester.pump();
    await tester.tap(find.text('Save note'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final notes = await ChatRepository(db).getAll();
    expect(notes.map((n) => n.body), contains('A calm day.'));
    expect(find.text('Wrapping up the day'), findsNothing);
    await cleanup(tester);
  });

  testWidgets('summary, streak risk and tomorrow preview render', (
    tester,
  ) async {
    final habitId = await HabitRepository(db)
        .create(name: 'Meditate', color: 0xFF2DD4A8, createdAt: DateTime(2020));

    await pumpOpener(
      tester,
      now: DateTime(2026, 6, 1, 21),
      overrides: [
        streakRisksProvider.overrideWithValue([
          StreakRisk(
            habitId: habitId,
            name: 'Meditate',
            currentStreak: 5,
            usualHour: 9,
            hoursOverdue: 3,
          ),
        ]),
      ],
    );
    await open(tester);

    expect(find.text('0 of 1 done today'), findsOneWidget);
    expect(find.text('Meditate · 5-day streak at risk'), findsOneWidget);
    expect(find.text('Tomorrow'), findsOneWidget);
    expect(find.text('1 habit due tomorrow'), findsOneWidget);
    expect(find.text('First up: Meditate'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('wrapUpEnabled false suppresses the ritual', (tester) async {
    SharedPreferences.setMockInitialValues({
      'settings.onboardingComplete': true,
      'settings.wrapUpEnabled': false,
    });
    await pumpOpener(tester, now: DateTime(2026, 6, 1, 21));
    await open(tester);

    expect(find.text('Wrapping up the day'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('wrapUpLastShown'), isNull);
    await cleanup(tester);
  });

  testWidgets('320dp and 2x text does not overflow', (tester) async {
    await pumpOpener(
      tester,
      now: DateTime(2026, 6, 1, 21),
      size: const Size(320, 800),
      textScale: 2,
    );
    await open(tester);

    expect(find.text('Wrapping up the day'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  testWidgets('Today opens the ritual after 20:00 through its clock', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrap(
        builder: (context, ref) =>
            TodayScreen(clock: () => DateTime(2026, 6, 1, 21)),
      ),
    );
    // The Today tab keeps animating, so step a bounded number of frames
    // instead of settling: settings load, then the post-frame callback opens
    // the sheet.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('Wrapping up the day'), findsOneWidget);
    await cleanup(tester);
  });

  // The shell keeps Today alive in an IndexedStack, so initState runs once per
  // session. These drive the resident-app triggers: app resume and re-tapping
  // the Today destination.
  group('resident app', () {
    Future<void> pumpApp(
      WidgetTester tester, {
      required DateTime Function() clock,
    }) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            wrapUpAutoShowProvider.overrideWithValue(true),
            wrapUpClockProvider.overrideWithValue(clock),
          ],
          child: const NowPillApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> resume(WidgetTester tester) async {
      // Round-trip through inactive so the resumed notification always
      // dispatches, even when the test binding starts resumed.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
    }

    testWidgets('resume before 20:00 keeps the ritual closed', (tester) async {
      await pumpApp(tester, clock: () => DateTime(2026, 6, 1, 19));
      await resume(tester);

      expect(find.text('Wrapping up the day'), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('wrapUpLastShown'), isNull);
      await cleanup(tester);
    });

    testWidgets('resume after 20:00 opens it once, then same-day suppression', (
      tester,
    ) async {
      var now = DateTime(2026, 6, 1, 19);
      await pumpApp(tester, clock: () => now);
      expect(find.text('Wrapping up the day'), findsNothing);

      now = DateTime(2026, 6, 1, 21);
      await resume(tester);
      expect(find.text('Wrapping up the day'), findsOneWidget);

      await tester.tap(find.text('Not now'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Wrapping up the day'), findsNothing);

      // A second resume the same day stays quiet.
      await resume(tester);
      expect(find.text('Wrapping up the day'), findsNothing);
      await cleanup(tester);
    });

    testWidgets('re-selecting Today after 20:00 opens it', (tester) async {
      var now = DateTime(2026, 6, 1, 19);
      await pumpApp(tester, clock: () => now);
      await tester.tap(find.text('Habits').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      now = DateTime(2026, 6, 1, 21);
      await tester.tap(find.text('Today').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.text('Wrapping up the day'), findsOneWidget);
      await cleanup(tester);
    });
  });
}
