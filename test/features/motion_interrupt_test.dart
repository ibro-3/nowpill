import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/motion/app_motion.dart';
import 'package:nowpill/core/motion/container_transform.dart';
import 'package:nowpill/core/motion/motion_scheme_provider.dart';
import 'package:nowpill/core/motion/shared_axis_switcher.dart';
import 'package:nowpill/core/router/app_router.dart';
import 'package:nowpill/core/widgets/check_pill.dart';
import 'package:nowpill/core/widgets/rolling_number.dart';
import 'package:nowpill/core/widgets/spring_draw_on.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/stats_engine.dart';
import 'package:nowpill/features/habits/habit_detail_screen.dart';
import 'package:nowpill/features/stats/widgets/weekly_bars.dart';
import 'package:nowpill/features/today/today_screen.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// Motion polish (Phase 10): interrupt/retarget sanity. Springs must survive
/// rapid taps mid-animation and motion-scheme switches mid-flight without
/// stacking animations, leaking controllers, or landing in a wrong state.
void main() {
  late AppDatabase db;

  setUp(() {
    db = createTestDatabase();
  });

  Widget wrap(Widget child, {bool osReduced = false}) {
    return ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: osReduced),
          child: M3ETheme(
            data: M3EThemeData.light(),
            child: MotionScope(child: child),
          ),
        ),
      ),
    );
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();
    // Flush the zero-duration stream-close timers drift schedules on close.
    await tester.pump();
  }

  /// Router-backed variant of [wrap] for tests that need a real push/pop
  /// (the container transform only exists as a page route).
  Widget wrapRouter(GoRouter router, {MotionTokens? tokens}) {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        if (tokens != null) motionTokensProvider.overrideWithValue(tokens),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        builder: (context, child) => M3ETheme(
          data: M3EThemeData.light(),
          child: MotionScope(child: child ?? const SizedBox.shrink()),
        ),
      ),
    );
  }

  Future<void> pumpRouterApp(WidgetTester tester, Widget app) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('rapid CheckPill taps retarget the spring and settle correctly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var checked = false;
    await tester.pumpWidget(
      wrap(
        StatefulBuilder(
          builder: (context, setState) => Center(
            child: CheckPill(
              checked: checked,
              semanticLabel: 'rapid-pill',
              onChanged: (v) => setState(() => checked = v),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // 7 rapid taps: each lands while the previous morph is still in flight.
    for (var i = 0; i < 7; i++) {
      await tester.tap(find.bySemanticsLabel('rapid-pill'));
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(checked, isTrue); // odd number of taps

    // Let the final spring settle; no exceptions, no stacked tickers.
    await tester.pump(const Duration(milliseconds: 900));
    expect(checked, isTrue);
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  testWidgets('motion scheme switch mid-animation retargets safely', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var checked = false;
    Widget tree({required bool reduced}) => wrap(
      StatefulBuilder(
        builder: (context, setState) => Center(
          child: CheckPill(
            checked: checked,
            semanticLabel: 'scheme-pill',
            onChanged: (v) => setState(() => checked = v),
          ),
        ),
      ),
      osReduced: reduced,
    );

    await tester.pumpWidget(tree(reduced: false));
    await tester.pump();

    // Start the expressive morph, then flip OS reduce-motion mid-flight.
    await tester.tap(find.bySemanticsLabel('scheme-pill'));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pumpWidget(tree(reduced: true));
    await tester.pump(const Duration(milliseconds: 60));

    // And back to expressive while still animating.
    await tester.pumpWidget(tree(reduced: false));
    await tester.pump(const Duration(milliseconds: 900));

    expect(checked, isTrue);
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  testWidgets('rapid habit check-in taps leave a consistent database', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final habits = HabitRepository(db);
    await habits.create(name: 'Meditate', color: 0xFF2DD4A8);

    await tester.pumpWidget(wrap(const TodayScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 6 rapid toggles (even → unchecked). Each tap fires while the pill morph
    // and streak odometer are still animating; the unique(habitId,date)
    // constraint and idempotent check-in must keep the DB consistent.
    for (var i = 0; i < 6; i++) {
      final label = i.isEven
          ? 'Check in Meditate'
          : 'Undo check-in for Meditate';
      // Unchecked, the Up Next card pill and the tile pill share the label;
      // the first match (the card) drives the same toggle.
      await tester.tap(find.bySemanticsLabel(label).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
    }
    await tester.pump(const Duration(milliseconds: 600));

    expect(await habits.getAllCheckins(), isEmpty);
    // Unchecked again: both the Up Next card and the tile offer check-in.
    expect(find.bySemanticsLabel('Check in Meditate'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  // --- v1.0 Phase 2 motion --------------------------------------------------

  testWidgets('rapid tab switches retarget the shared-axis springs without '
      'stacking tickers', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Widget switcher(int index) => wrap(
      SharedAxisSwitcher(
        switchKey: index,
        index: index,
        child: SizedBox(key: ValueKey('tab-$index'), width: 300, height: 400),
      ),
    );

    await tester.pumpWidget(switcher(0));
    await tester.pump();

    // 8 switches at 30ms: every one lands while the previous slide is still
    // in flight. A stack would add a ticker per tap; a retarget keeps the two
    // live springs (one spatial, one effects).
    for (var i = 1; i <= 8; i++) {
      await tester.pumpWidget(switcher(i % 4));
      await tester.pump(const Duration(milliseconds: 30));
      expect(
        tester.binding.transientCallbackCount,
        lessThanOrEqualTo(2),
        reason: 'one spatial + one effects spring, never a stack',
      );
    }

    await tester.pump(const Duration(milliseconds: 1200));
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  testWidgets('mid-flight detail push/pop disposes the container transform', (
    tester,
  ) async {
    final habits = HabitRepository(db);
    await habits.create(name: 'Meditate', color: 0xFF2DD4A8);

    final router = buildRouter();
    addTearDown(router.dispose);
    await pumpRouterApp(tester, wrapRouter(router));

    router.go(AppRoutes.habits);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Push, then pop while the badge flight is still in the air: the route
    // reverses its springs instead of tearing them down mid-tick.
    await tester.tap(find.text('Meditate'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(ContainerTransform.flightKey), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byKey(ContainerTransform.flightKey), findsOneWidget);
    router.pop();
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.byType(HabitDetailScreen), findsNothing);
    expect(find.byKey(ContainerTransform.flightKey), findsNothing);
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  testWidgets('rapid chart data changes retarget the draw-on spring', (
    tester,
  ) async {
    List<WeekSummary> weeks(int seed) => [
      for (var i = 0; i < 8; i++)
        WeekSummary(
          weekStart: DateTime(2026, 1, 5).add(Duration(days: 7 * i)),
          habitCheckins: seed + i,
        ),
    ];

    Widget bars(int seed) => wrap(
      SizedBox(
        width: 600,
        height: 300,
        child: WeeklyBars(
          weeks: weeks(seed),
          thisWeekTotal: seed * 8,
          lastWeekTotal: seed,
        ),
      ),
    );

    double firstBar() => tester
        .widget<BarChart>(find.byType(BarChart))
        .data
        .barGroups
        .first
        .barRods
        .first
        .toY;

    await tester.pumpWidget(bars(1));
    await tester.pump(const Duration(milliseconds: 100));
    final before = firstBar();
    expect(before, greaterThan(0));

    // New data mid-flight: the draw-on keeps its value and velocity. A
    // restart would snap every bar back to the baseline.
    await tester.pumpWidget(bars(1));
    expect(firstBar(), closeTo(before, 1e-6));
    await tester.pump(const Duration(milliseconds: 40));
    await tester.pumpWidget(bars(2));
    expect(firstBar(), greaterThan(0));
    expect(tester.binding.transientCallbackCount, lessThanOrEqualTo(1));

    await tester.pump(const Duration(milliseconds: 1500));
    expect(firstBar(), closeTo(2, 0.001));
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  // --- Reduced motion, one assertion per Phase 2 motion widget --------------

  testWidgets('reduced motion renders the shared-axis switch statically', (
    tester,
  ) async {
    Widget switcher(int index) => wrap(
      SharedAxisSwitcher(
        switchKey: index,
        index: index,
        child: SizedBox(key: ValueKey('tab-$index'), width: 200, height: 100),
      ),
      osReduced: true,
    );

    await tester.pumpWidget(switcher(0));
    await tester.pumpWidget(switcher(1));

    expect(find.byKey(const ValueKey('tab-1')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SharedAxisSwitcher),
        matching: find.byType(Opacity),
      ),
      findsNothing,
    );
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  testWidgets('reduced motion snaps the rolling number', (tester) async {
    const style = TextStyle(fontSize: 20);
    await tester.pumpWidget(
      wrap(const RollingNumber(value: 3, style: style), osReduced: true),
    );
    await tester.pumpWidget(
      wrap(const RollingNumber(value: 9, style: style), osReduced: true),
    );
    await tester.pump();

    expect(find.text('9'), findsOneWidget);
    expect(find.byKey(const Key('rolling-number-incoming')), findsNothing);
    expect(find.byKey(const Key('rolling-number-outgoing')), findsNothing);
    expect(tester.binding.transientCallbackCount, 0);
    await cleanup(tester);
  });

  testWidgets('reduced motion completes the chart draw-on immediately', (
    tester,
  ) async {
    final seen = <double>[];
    await tester.pumpWidget(
      wrap(
        SpringDrawOn(
          child: const SizedBox(width: 100, height: 50),
          progressBuilder: (context, progress, child) {
            seen.add(progress);
            return child;
          },
        ),
        osReduced: true,
      ),
    );

    expect(seen.single, 1.0);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pump(const Duration(milliseconds: 500));
    expect(seen.last, 1.0);
    await cleanup(tester);
  });

  testWidgets('reduced motion keeps the detail push on the plain fallback', (
    tester,
  ) async {
    final habits = HabitRepository(db);
    await habits.create(name: 'Stretch', color: 0xFFEF5DA8);

    final router = buildRouter();
    addTearDown(router.dispose);
    await pumpRouterApp(
      tester,
      wrapRouter(router, tokens: MotionTokens.standard),
    );

    router.go(AppRoutes.habits);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('Stretch'));
    await tester.pump();

    for (var i = 0; i < 10; i++) {
      expect(find.byKey(ContainerTransform.flightKey), findsNothing);
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.byType(HabitDetailScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });
}
