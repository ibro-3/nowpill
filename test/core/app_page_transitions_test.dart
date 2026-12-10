import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/motion/app_motion.dart';
import 'package:nowpill/core/motion/app_page_transitions.dart';
import 'package:nowpill/core/motion/container_transform.dart';
import 'package:nowpill/core/motion/motion_scheme_provider.dart';
import 'package:nowpill/core/router/app_router.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/features/habits/habit_detail_screen.dart';
import 'package:nowpill/features/runner/routine_runner_screen.dart';
import 'package:nowpill/features/settings/settings_screen.dart';
import 'package:nowpill/features/today/today_screen.dart';
import 'package:nowpill/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// Task 13: Android page transitions are spring-settled through the app's
/// [PageTransitionsTheme]; every other platform keeps its Material default.
///
/// Predictive back is device-gated: the framework's back-gesture detector is
/// private to material, so a custom builder cannot receive gesture progress in
/// Flutter 3.50 (documented in `app_page_transitions.dart`). The gesture itself
/// is recorded as a manual check, not asserted here.
void main() {
  group('NowPillPageTransitions', () {
    test(
      'Android gets the app builder; other platforms keep their default',
      () {
        final builders = NowPillPageTransitions.theme.builders;
        final defaults = const PageTransitionsTheme().builders;

        expect(
          builders[TargetPlatform.android],
          isA<NowPillPageTransitionsBuilder>(),
        );
        for (final platform in defaults.keys.where(
          (platform) => platform != TargetPlatform.android,
        )) {
          expect(
            builders[platform]!.runtimeType,
            defaults[platform]!.runtimeType,
            reason: '$platform keeps its Material (M3E) default transition',
          );
        }
        expect(builders.keys.toSet(), defaults.keys.toSet());
      },
    );

    test('apply() swaps only the page transitions theme', () {
      final base = ThemeData(useMaterial3: true);
      final applied = NowPillPageTransitions.apply(base);

      expect(applied.pageTransitionsTheme, same(NowPillPageTransitions.theme));
      expect(applied.platform, base.platform);
      expect(applied.colorScheme, base.colorScheme);
      expect(applied.useMaterial3, base.useMaterial3);
    });
  });

  group('SpringPageTransitionsBuilder', () {
    testWidgets('a pushed MaterialPageRoute uses the app builder and pops '
        'cleanly', (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: NowPillPageTransitions.apply(
            ThemeData(useMaterial3: true, platform: TargetPlatform.android),
          ),
          home: const Scaffold(body: Text('home')),
        ),
      );

      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('next')),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      expect(
        find.ancestor(
          of: find.text('next'),
          matching: find.byType(SpringPageTransition),
        ),
        findsOneWidget,
      );
      final midFlight = tester.widget<Opacity>(
        find
            .descendant(
              of: find.ancestor(
                of: find.text('next'),
                matching: find.byType(SpringPageTransition),
              ),
              matching: find.byType(Opacity),
            )
            .first,
      );
      expect(midFlight.opacity, greaterThan(0));
      expect(midFlight.opacity, lessThan(1));
      final route = ModalRoute.of(tester.element(find.text('next')))!;
      expect(route.transitionDuration, M3EMotion.long1);

      await tester.pumpAndSettle();
      expect(find.text('next'), findsOneWidget);
      expect(
        tester
            .widget<Opacity>(
              find
                  .descendant(
                    of: find.ancestor(
                      of: find.text('next'),
                      matching: find.byType(SpringPageTransition),
                    ),
                    matching: find.byType(Opacity),
                  )
                  .first,
            )
            .opacity,
        1,
      );

      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(SpringPageTransition), findsWidgets);

      await tester.pumpAndSettle();
      expect(find.text('next'), findsNothing);
      expect(find.text('home'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the reverse transition settles its visuals early instead of '
        'idling at full opacity', (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: NowPillPageTransitions.apply(
            ThemeData(useMaterial3: true, platform: TargetPlatform.android),
          ),
          home: const Scaffold(body: Text('home')),
        ),
      );
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('next')),
        ),
      );
      await tester.pumpAndSettle();

      Opacity opacityOf(String label) => tester.widget<Opacity>(
        find
            .descendant(
              of: find.ancestor(
                of: find.text(label),
                matching: find.byType(SpringPageTransition),
              ),
              matching: find.byType(Opacity),
            )
            .first,
      );

      navigator.currentState!.pop();
      await tester.pump();
      // A third of the 450ms reverse leg: the spring must already be at rest,
      // not still sitting on the settled tail of the forward simulation.
      await tester.pump(const Duration(milliseconds: 150));

      expect(
        opacityOf('next').opacity,
        lessThanOrEqualTo(0.01),
        reason:
            'the popping page must not stay fully visible for most of the '
            'pop and then whip away at the end',
      );
      expect(
        opacityOf('home').opacity,
        greaterThanOrEqualTo(0.99),
        reason: 'the page below must be revealed promptly',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('reduced motion falls back to the framework transition', (
      tester,
    ) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            motionTokensProvider.overrideWithValue(MotionTokens.standard),
          ],
          child: MaterialApp(
            navigatorKey: navigator,
            theme: NowPillPageTransitions.apply(
              ThemeData(useMaterial3: true, platform: TargetPlatform.android),
            ),
            builder: (context, child) =>
                MotionScope(child: child ?? const SizedBox.shrink()),
            home: const Scaffold(body: Text('home')),
          ),
        ),
      );

      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('next')),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      expect(find.byType(SpringPageTransition), findsNothing);

      await tester.pumpAndSettle();
      expect(find.text('next'), findsOneWidget);

      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('next'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('router', () {
    late AppDatabase db;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      db = createTestDatabase();
    });

    tearDown(() async {
      await db.close();
    });

    Widget wrap(GoRouter router) {
      return ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp.router(
          routerConfig: router,
          theme: NowPillPageTransitions.apply(
            ThemeData(useMaterial3: true, platform: TargetPlatform.android),
          ),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          builder: (context, child) => M3ETheme(
            data: M3EThemeData.light(),
            child: MotionScope(child: child ?? const SizedBox.shrink()),
          ),
        ),
      );
    }

    Future<void> pumpApp(WidgetTester tester, Widget app) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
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

    Future<GoRouter> boot(WidgetTester tester) async {
      final router = buildRouter();
      addTearDown(router.dispose);
      await pumpApp(tester, wrap(router));
      return router;
    }

    testWidgets('Settings is pushed through the app builder and pops cleanly', (
      tester,
    ) async {
      final router = await boot(tester);

      unawaited(router.push(AppRoutes.settings));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        find.ancestor(
          of: find.byType(SettingsScreen),
          matching: find.byType(SpringPageTransition),
        ),
        findsOneWidget,
      );

      await pumpBounded(tester);
      expect(find.byType(SettingsScreen), findsOneWidget);

      router.pop();
      await tester.pump();
      await pumpBounded(tester);
      expect(find.byType(SettingsScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the routine runner is pushed through the app builder and '
        'pops cleanly', (tester) async {
      final router = await boot(tester);

      unawaited(router.push('/runner/1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        find.ancestor(
          of: find.byType(RoutineRunnerScreen),
          matching: find.byType(SpringPageTransition),
        ),
        findsOneWidget,
      );

      await pumpBounded(tester);
      expect(find.byType(RoutineRunnerScreen), findsOneWidget);

      router.pop();
      await tester.pump();
      await pumpBounded(tester);
      expect(find.byType(RoutineRunnerScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a habit detail deep link uses the app builder and pops '
        'cleanly', (tester) async {
      final id = await HabitRepository(db)
          .create(name: 'Meditate', color: 0xFF2DD4A8);
      final router = await boot(tester);

      unawaited(router.push('/habits/$id'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      // The detail route itself must be a MaterialPage so the theme's
      // transition applies; the shell route's own transition is an ancestor
      // of everything in the branch navigator and would make a plain
      // `find.ancestor` pass even for the container-transform route.
      final route = ModalRoute.of(
        tester.element(find.byType(HabitDetailScreen)),
      )!;
      expect(route.settings, isA<MaterialPage<void>>());

      await pumpBounded(tester);
      expect(find.byType(HabitDetailScreen), findsOneWidget);

      router.pop();
      await tester.pump();
      await pumpBounded(tester);
      expect(find.byType(HabitDetailScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a card tap still opens habit detail through the container '
        'transform', (tester) async {
      await HabitRepository(db).create(name: 'Meditate', color: 0xFF2DD4A8);
      final router = await boot(tester);

      router.go(AppRoutes.habits);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Meditate'));
      await tester.pump();
      await tester.pump();

      expect(find.byKey(ContainerTransform.flightKey), findsOneWidget);

      await pumpBounded(tester);
      expect(find.byType(HabitDetailScreen), findsOneWidget);
      expect(find.byKey(ContainerTransform.flightKey), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('NowPillApp', () {
    testWidgets('the live theme installs the app page transitions', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'settings.onboardingComplete': true,
      });
      tester.view.physicalSize = const Size(1280, 900);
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

      final theme = Theme.of(tester.element(find.byType(TodayScreen)));
      expect(
        theme.pageTransitionsTheme.builders[TargetPlatform.android],
        isA<NowPillPageTransitionsBuilder>(),
        reason: 'main.dart must project the motion theme onto Material widgets',
      );
      expect(
        theme.pageTransitionsTheme.builders[TargetPlatform.linux]!.runtimeType,
        const PageTransitionsTheme()
            .builders[TargetPlatform.linux]!
            .runtimeType,
        reason: 'other platforms keep their Material (M3E) default',
      );
    });
  });
}
