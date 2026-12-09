import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/motion/app_motion.dart';
import 'package:nowpill/core/motion/motion_scheme_provider.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/features/habits/widgets/milestone_ceremony.dart';
import 'package:nowpill/features/today/today_screen.dart';
import 'package:nowpill/features/today/widgets/confetti_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// Hero #2: the milestone ceremony. The badge morphs and blooms on the hero
/// spatial spring, the confetti rides the celebration spring, and reduced
/// motion collapses the whole moment to a static badge.
void main() {
  const badgeKey = ValueKey('milestone-ceremony-badge');
  const ringKey = ValueKey('milestone-ceremony-ring');
  const confettiKey = ValueKey('milestone-ceremony-confetti');
  const dismissKey = ValueKey('milestone-ceremony-dismiss');

  Widget wrap(Widget child, {List<Override> overrides = const []}) {
    return ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: M3ETheme(
          data: M3EThemeData.light(),
          child: Scaffold(body: MotionScope(child: child)),
        ),
      ),
    );
  }

  // m11 is the horizontal scale: z stays 1, so getMaxScaleOnAxis would
  // always report at least 1.
  double badgeScale(WidgetTester tester) =>
      tester.widget<Transform>(find.byKey(badgeKey)).transform.storage[0];

  /// Lets the bounded confetti timer fire, then disposes the tree so no
  /// ticker outlives the test.
  Future<void> cleanup(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  testWidgets('renders the day count and habit name', (tester) async {
    await tester.pumpWidget(
      wrap(
        MilestoneCeremony(days: 365, habitName: 'Meditate', onDismiss: () {}),
      ),
    );
    await tester.pump();

    expect(find.text('365 days of showing up'), findsOneWidget);
    expect(find.text('You and Meditate made this.'), findsOneWidget);
    expect(find.byKey(badgeKey), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('badge spring fires and confetti joins the celebration', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(MilestoneCeremony(days: 7, habitName: 'Meditate', onDismiss: () {})),
    );
    await tester.pump();
    final atRest = badgeScale(tester);

    await tester.pump(const Duration(milliseconds: 120));
    expect(
      badgeScale(tester),
      greaterThan(atRest),
      reason: 'the badge should spring from its rest scale',
    );
    expect(find.byKey(ringKey), findsOneWidget);

    // The confetti trails the bloom; by 400ms it has fired.
    await tester.pump(const Duration(milliseconds: 300));
    final confetti = tester.widget<ConfettiOverlay>(find.byKey(confettiKey));
    expect(confetti.playToken, greaterThan(0));
    await cleanup(tester);
  });

  testWidgets('reduced motion renders the badge statically, no confetti', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        MilestoneCeremony(days: 30, habitName: 'Read', onDismiss: () {}),
        overrides: [
          motionTokensProvider.overrideWithValue(MotionTokens.standard),
        ],
      ),
    );
    await tester.pump();

    expect(find.text('30 days of showing up'), findsOneWidget);
    expect(find.byType(ConfettiOverlay), findsNothing);
    expect(find.byKey(ringKey), findsNothing);
    expect(badgeScale(tester), 1.0);

    await tester.pump(const Duration(milliseconds: 400));
    expect(badgeScale(tester), 1.0);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('button and scrim both dismiss', (tester) async {
    var dismissals = 0;
    await tester.pumpWidget(
      wrap(
        MilestoneCeremony(
          days: 100,
          habitName: 'Meditate',
          onDismiss: () => dismissals++,
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(dismissKey));
    expect(dismissals, 1);

    // Tapping outside the card hits the modal scrim.
    await tester.tapAt(const Offset(8, 8));
    expect(dismissals, 2);
    await cleanup(tester);
  });

  testWidgets('fits 320dp at 2x text', (tester) async {
    tester.view.physicalSize = const Size(320, 560);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      wrap(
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
    await cleanup(tester);
  });

  group('in the Today loop', () {
    late AppDatabase db;

    setUp(() => db = createTestDatabase());

    Future<void> pumpToday(WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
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
    }

    testWidgets('undo clears the ceremony and it stays one-shot', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final habits = HabitRepository(db);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final habitId = await habits.create(
        name: 'Meditate',
        color: 0xFF2DD4A8,
        createdAt: today.subtract(const Duration(days: 6)),
      );
      for (var i = 1; i <= 6; i++) {
        await habits.checkIn(
          habitId,
          formatDate(today.subtract(Duration(days: i))),
        );
      }

      await pumpToday(tester);
      expect(find.byType(MilestoneCeremony), findsNothing);

      await tester.tap(find.bySemanticsLabel('Check in Meditate').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(MilestoneCeremony), findsOneWidget);
      expect(find.text('7 days of showing up'), findsOneWidget);

      // Undo sits behind the ceremony until it is dismissed.
      await tester.tap(find.byKey(dismissKey));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Undo check-in for Meditate'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(MilestoneCeremony), findsNothing);

      // The milestone was consumed: checking in again does not replay it.
      await tester.tap(find.bySemanticsLabel('Check in Meditate').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(MilestoneCeremony), findsNothing);

      // Dispose the tree, let the last in-flight check-in settle, then close
      // the database so no query is still queued behind the fake clock.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await db.close();
    });
  });
}
