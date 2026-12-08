import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/test_database.dart';

/// Task 10 breakpoint matrix for the adaptive shell.
///
/// Widths straddle every M3 window-class boundary: <600 compact (bar),
/// 600–839 medium (collapsed rail), >=840 expanded window (expanded rail).
/// Height stays at 900dp (matrix) so width alone decides bar vs rail — the
/// shell's 500dp short-landscape fallback is a separate local decision.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'settings.onboardingComplete': true,
    });
  });

  /// Boots the full app (which mounts `AppShell`) at [width]dp with an
  /// isolated in-memory DB.
  Future<void> bootApp(
    WidgetTester tester,
    double width, {
    double height = 900,
  }) async {
    tester.view.physicalSize = Size(width, height);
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

  Future<void> resizeTo(
    WidgetTester tester,
    double width, {
    double height = 900,
  }) async {
    tester.view.physicalSize = Size(width, height);
    await tester.pump();
    // Flush the rail's 320ms type-change timer so no fake timer is left
    // pending at teardown (collapsed -> expanded arms one in didUpdateWidget).
    await tester.pump(const Duration(milliseconds: 400));
  }

  M3ENavigationRail railOf(WidgetTester tester) =>
      tester.widget<M3ENavigationRail>(find.byType(M3ENavigationRail));

  /// Destination labels the rail widget was built with, in order.
  List<String?> railLabels(M3ENavigationRail rail) => [
    for (final section in rail.sections)
      for (final destination in section.destinations) destination.label,
  ];

  Finder railText(String label) => find.descendant(
    of: find.byType(M3ENavigationRail),
    matching: find.text(label),
  );

  const widths = [
    320.0,
    599.0,
    600.0,
    839.0,
    840.0,
    1199.0,
    1200.0,
    1599.0,
    1600.0,
  ];

  for (final width in widths) {
    testWidgets('at ${width.toInt()}dp: '
        '${width < 600
            ? "navigation bar"
            : width < 840
            ? "collapsed rail"
            : "expanded rail"}', (tester) async {
      await bootApp(tester, width);

      if (width < 600) {
        // Compact window: bottom bar, no rail.
        expect(find.byType(M3ENavigationBar), findsOneWidget);
        expect(find.byType(M3ENavigationRail), findsNothing);
      } else {
        expect(find.byType(M3ENavigationRail), findsOneWidget);
        expect(find.byType(M3ENavigationBar), findsNothing);

        final rail = railOf(tester);
        if (width < 840) {
          // Medium window (600-839): collapsed rail, primary destinations
          // only — no secondary section.
          expect(rail.type, M3ENavigationRailType.collapsed);
          expect(railLabels(rail), ['Today', 'Habits', 'Stats', 'To me']);
          expect(railText('Search'), findsNothing);
          expect(railText('Archived habits'), findsNothing);
        } else {
          // Expanded window and up (>=840): expanded rail at the pinned
          // 220dp M3-minimum width, secondary destinations in a second
          // rail section.
          expect(rail.type, M3ENavigationRailType.expanded);
          expect(rail.expandedWidth, 220);
          expect(railLabels(rail), [
            'Today',
            'Habits',
            'Stats',
            'To me',
            'Search',
            'Archived habits',
          ]);
          expect(railText('Search'), findsOneWidget);
          expect(railText('Archived habits'), findsOneWidget);
        }
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('resize 840 -> 500 -> 840 preserves branch and scroll state', (
    tester,
  ) async {
    // A 600dp-tall window keeps Today's feed scrollable while staying above
    // the shell's 500dp short-landscape fallback, so the rail applies.
    await bootApp(tester, 840, height: 600);
    expect(railOf(tester).type, M3ENavigationRailType.expanded);

    // Scroll the Today branch part-way down its feed. The predicate picks
    // the feed's own vertical scrollable over the weekday strip's
    // horizontal PageView nested inside it.
    final todayScrollable = find.descendant(
      of: find.byType(CustomScrollView),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      ),
    );
    final scrollState = tester.state<ScrollableState>(todayScrollable);
    expect(scrollState.position.maxScrollExtent, greaterThan(0));
    final target = math.min(80.0, scrollState.position.maxScrollExtent * 0.5);
    scrollState.position.jumpTo(target);
    await tester.pump(const Duration(milliseconds: 300));
    final recordedOffset = tester
        .state<ScrollableState>(todayScrollable)
        .position
        .pixels;
    expect(recordedOffset, greaterThan(0));

    // Leave Today for Habits, then resize across the bar/rail boundary both
    // ways. The selected branch must survive every layout change.
    await tester.tap(railText('Habits'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(railOf(tester).selectedIndex, 1);

    await resizeTo(tester, 500, height: 600);
    expect(find.byType(M3ENavigationRail), findsNothing);
    final bar = tester.widget<M3ENavigationBar>(find.byType(M3ENavigationBar));
    expect(bar.selectedIndex, 1);

    await resizeTo(tester, 840, height: 600);
    expect(railOf(tester).type, M3ENavigationRailType.expanded);
    expect(railOf(tester).selectedIndex, 1);

    // Back on Today, its scroll offset is where we left it: the hidden
    // branch kept its state through the branch switch and both resizes.
    await tester.tap(railText('Today'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(railOf(tester).selectedIndex, 0);
    final restoredOffset = tester
        .state<ScrollableState>(todayScrollable)
        .position
        .pixels;
    expect(restoredOffset, closeTo(recordedOffset, 2));
    expect(tester.takeException(), isNull);
  });
}
