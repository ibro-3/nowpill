import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:nowpill/core/router/app_router.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/features/habits/archived_habits_screen.dart';
import 'package:nowpill/features/planner/planner_sheet.dart';
import 'package:nowpill/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/test_database.dart';

/// IA cohesion: every feature has one canonical home.
///
/// - Today: the daily loop and search.
/// - Habits: the habit library, the planner entry, templates and the
///   archived-habit manager.
/// - Stats: growth, trophies and sharing.
/// - To me: the journal.
/// - Settings: a pushed route.
///
/// The expanded rail only carries destinations that are not already in an
/// app bar, so Archived habits must not appear there.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'settings.onboardingComplete': true,
    });
  });

  /// Boots the real app with an isolated in-memory DB and registers teardown
  /// that flushes drift's stream timers and closes it inside the test zone.
  Future<void> boot(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final db = createTestDatabase();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await db.close();
    });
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

  testWidgets('expanded rail lists Search but not Archived habits', (
    tester,
  ) async {
    await boot(tester, const Size(1280, 900));

    final rail = find.byType(M3ENavigationRail);
    expect(rail, findsOneWidget);
    expect(
      find.descendant(of: rail, matching: find.text('Search')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: rail, matching: find.text('Archived habits')),
      findsNothing,
      reason: 'Archived habits has one home: the Habits app bar',
    );

    // Archived habits stays reachable from its canonical home.
    await tester.tap(find.descendant(of: rail, matching: find.text('Habits')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byKey(const ValueKey('archived-habits-action')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(ArchivedHabitsScreen), findsOneWidget);
  });

  testWidgets('Habits keeps the planner entry', (tester) async {
    await boot(tester, const Size(390, 844));

    await tester.tap(find.text('Habits').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.bySemanticsLabel('Planner').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(PlannerSheet), findsOneWidget);
  });

  test('archived habits deep link still resolves to its own route', () {
    final router = buildRouter();
    addTearDown(router.dispose);

    final match = router.configuration.findMatch(
      Uri.parse(AppRoutes.archivedHabits),
    );
    var leaf = match.matches.last;
    while (leaf is ShellRouteMatch) {
      leaf = leaf.matches.last;
    }
    expect(
      (leaf as RouteMatch).route.name,
      AppRouteNames.archivedHabits,
      reason: 'the /habits/:id branch must not shadow /habits/archived',
    );
  });
}
