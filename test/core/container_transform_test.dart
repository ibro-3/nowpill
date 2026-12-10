import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/motion/app_motion.dart';
import 'package:nowpill/core/motion/container_transform.dart';
import 'package:nowpill/core/motion/motion_scheme_provider.dart';
import 'package:nowpill/core/motion/shape_morph.dart';
import 'package:nowpill/core/router/app_router.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/features/habits/habit_detail_screen.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// Task 10: the habit card's badge flies into the detail header through a
/// [ContainerTransformRoute], while deep links and reduced motion keep the
/// plain fade-forwards fallback.
void main() {
  late AppDatabase db;

  setUp(() {
    db = createTestDatabase();
    ContainerTransformSources.clear();
  });

  tearDown(() async {
    await db.close();
  });

  Widget wrap(GoRouter router, {MotionTokens? tokens}) {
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

  Future<void> pumpApp(
    WidgetTester tester,
    Widget app, {
    Size size = const Size(420, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Unmount the app before the group tearDown closes the database: live
    // provider subscriptions and the reminder timer must be disposed first
    // (tear-downs run last-in-first-out).
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    });
    await tester.pumpWidget(app);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> pumpBounded(
    WidgetTester tester, {
    int steps = 20,
    int stepMs = 100,
  }) async {
    for (var i = 0; i < steps; i++) {
      await tester.pump(Duration(milliseconds: stepMs));
    }
  }

  testWidgets('a card tap opens the detail through the container transform', (
    tester,
  ) async {
    final repo = HabitRepository(db);
    await repo.create(name: 'Meditate', color: 0xFF2DD4A8);

    final router = buildRouter();
    addTearDown(router.dispose);
    await pumpApp(tester, wrap(router));

    router.go(AppRoutes.habits);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Meditate'), findsOneWidget);
    await tester.tap(find.text('Meditate'));
    // Two frames: the navigator pushes the page, then builds its transition.
    await tester.pump();
    await tester.pump();

    expect(
      find.byKey(ContainerTransform.flightKey),
      findsOneWidget,
      reason: 'the badge flight is an overlay on the pushed detail route',
    );

    // Bounded pumps only: M3E springs settle but never tick forever.
    await pumpBounded(tester);

    expect(find.byType(HabitDetailScreen), findsOneWidget);
    expect(find.byKey(ContainerTransform.flightKey), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the flight starts exactly on the card badge beside the rail', (
    tester,
  ) async {
    final repo = HabitRepository(db);
    final id = await repo.create(name: 'Meditate', color: 0xFF2DD4A8);

    final router = buildRouter();
    addTearDown(router.dispose);
    // 800dp: the shell shows the navigation rail, so the branch navigator
    // (and the flight Stack) does not start at the window origin.
    await pumpApp(tester, wrap(router), size: const Size(800, 900));

    router.go(AppRoutes.habits);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final badge = find.descendant(
      of: find.byKey(ValueKey('habit-$id')),
      matching: find.byType(MorphingShape),
    );
    expect(badge, findsOneWidget);
    final sourceRect = tester.getRect(badge);

    await tester.tap(find.text('Meditate'));
    await tester.pump();
    await tester.pump();

    // The overlay is positioned in the branch navigator's space; it must land
    // on the badge's real on-screen rect, not a rail-width-shifted copy.
    final flightRect = tester.getRect(find.byKey(ContainerTransform.flightKey));
    expect((flightRect.topLeft - sourceRect.topLeft).distance, lessThan(2));
    expect(
      (flightRect.bottomRight - sourceRect.bottomRight).distance,
      lessThan(2),
    );

    // Route bookkeeping uses the M3 duration token, never a local constant.
    final route = ModalRoute.of(
      tester.element(find.byType(HabitDetailScreen)),
    )!;
    expect(route.transitionDuration, M3EMotion.long1);
    expect(route.reverseTransitionDuration, M3EMotion.long1);

    await pumpBounded(tester);
    expect(find.byKey(ContainerTransform.flightKey), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a direct deep link to /habits/:id falls back without throwing', (
    tester,
  ) async {
    final repo = HabitRepository(db);
    final id = await repo.create(name: 'Read', color: 0xFF5B8DEF);

    final router = buildRouter();
    addTearDown(router.dispose);
    await pumpApp(tester, wrap(router));

    router.go('/habits/$id');
    await tester.pump();

    // The fallback is the standard fade-forwards transition: never a flight.
    for (var i = 0; i < 10; i++) {
      expect(find.byKey(ContainerTransform.flightKey), findsNothing);
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.byType(HabitDetailScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion keeps the fade-forwards fallback', (
    tester,
  ) async {
    final repo = HabitRepository(db);
    await repo.create(name: 'Stretch', color: 0xFFEF5DA8);

    final router = buildRouter();
    addTearDown(router.dispose);
    await pumpApp(tester, wrap(router, tokens: MotionTokens.standard));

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
  });

  testWidgets('a source rect that scrolled off-screen falls back', (
    tester,
  ) async {
    final repo = HabitRepository(db);
    final id = await repo.create(name: 'Journal', color: 0xFF9B6DFF);

    final router = buildRouter();
    addTearDown(router.dispose);
    await pumpApp(tester, wrap(router));

    // A stale tap record whose card is no longer on screen.
    ContainerTransformSources.register(
      id,
      const ContainerTransformSource(rect: Rect.fromLTWH(-400, -400, 44, 44)),
    );
    router.go('/habits/$id');
    await tester.pump();

    for (var i = 0; i < 10; i++) {
      expect(find.byKey(ContainerTransform.flightKey), findsNothing);
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.byType(HabitDetailScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('ContainerTransformFlightProgress', () {
    test('keeps morph geometry inside 0..1', () {
      expect(const ContainerTransformFlightProgress(0.4).geometry, 0.4);
      expect(const ContainerTransformFlightProgress(1.12).geometry, 1.0);
      expect(const ContainerTransformFlightProgress(-0.05).geometry, 0.0);
    });

    test('renders spring overshoot as a small scale, never extra geometry', () {
      expect(const ContainerTransformFlightProgress(0.8).scale, 1.0);
      final overshoot = const ContainerTransformFlightProgress(1.12).scale;
      expect(overshoot, greaterThan(1.0));
      expect(overshoot, lessThanOrEqualTo(1.06));
    });
  });

  group('ContainerTransformSources', () {
    test('is a one-shot mailbox', () {
      const source = ContainerTransformSource(
        rect: Rect.fromLTWH(4, 8, 44, 44),
      );
      ContainerTransformSources.register(7, source);
      expect(ContainerTransformSources.take(7), same(source));
      expect(ContainerTransformSources.take(7), isNull);
    });
  });
}
