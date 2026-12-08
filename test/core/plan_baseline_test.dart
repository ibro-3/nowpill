import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:motor/motor.dart';
import 'package:nowpill/core/layout/app_breakpoints.dart';
import 'package:nowpill/core/motion/app_motion.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/habit_schedule.dart';
import 'package:nowpill/domain/streak_engine.dart';
import 'package:nowpill/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/test_database.dart';

/// Baseline regression suite for the competitor-upgrade plan (Task 1).
///
/// These tests pin the CURRENT (v0.16) behaviour of the interfaces later
/// tasks will touch — window-class breakpoints, adaptive navigation, motion
/// tokens, and the streak replay — so a later change shows up here as an
/// explicit, reviewable supersession rather than a silent drift. Record
/// current behaviour verbatim; do not "fix" it in this suite.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'settings.onboardingComplete': true,
    });
  });

  /// Boots the full app (which mounts `AppShell`) at [width]dp × 900dp with
  /// an isolated in-memory DB. Height stays above the shell's 500dp
  /// short-landscape threshold so width alone decides bar vs rail.
  Future<void> bootApp(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 900);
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

  Future<void> resizeTo(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 900);
    await tester.pump();
    // Flush the rail's 320ms type-change timer so no fake timer is left
    // pending at teardown (collapsed -> expanded arms one in didUpdateWidget).
    await tester.pump(const Duration(milliseconds: 400));
  }

  group('adaptive navigation (AppShell via NowPillApp)', () {
    testWidgets('baseline: rail replaces bar at the exact M3 boundary', (
      tester,
    ) async {
      // Pump AppShell in a 599dp-wide window -> navigation bar present.
      await bootApp(tester, 599);
      expect(find.byType(M3ENavigationBar), findsOneWidget);
      expect(find.byType(M3ENavigationRail), findsNothing);

      // Pump AppShell in a 600dp-wide window -> navigation rail present.
      // (Record current behavior verbatim; Task 10 changes the *expanded*
      // threshold, not this bar/rail boundary.)
      await resizeTo(tester, 600);
      expect(find.byType(M3ENavigationRail), findsOneWidget);
      expect(find.byType(M3ENavigationBar), findsNothing);

      final rail = tester.widget<M3ENavigationRail>(
        find.byType(M3ENavigationRail),
      );
      expect(rail.type, M3ENavigationRailType.collapsed);
      expect(tester.takeException(), isNull);
    });

    testWidgets('baseline: expanded rail starts at 840dp (Task 10)', (
      tester,
    ) async {
      // Superseded by Task 10: the expanded rail starts at the M3
      // expanded-window threshold (840dp), not the former local 1200dp
      // large threshold. The 599/600 bar/rail boundary above is unchanged.
      await bootApp(tester, 839);
      var rail = tester.widget<M3ENavigationRail>(
        find.byType(M3ENavigationRail),
      );
      expect(rail.type, M3ENavigationRailType.collapsed);

      await resizeTo(tester, 840);
      rail = tester.widget<M3ENavigationRail>(find.byType(M3ENavigationRail));
      expect(rail.type, M3ENavigationRailType.expanded);
      expect(tester.takeException(), isNull);
    });
  });

  group('window classes', () {
    test('baseline: AppBreakpoints.ofWidth pins the M3 boundaries', () {
      expect(AppBreakpoints.compactMax, 600);
      expect(AppBreakpoints.largeMin, 1200);
      expect(AppBreakpoints.ofWidth(599), AppWindowSize.compact);
      expect(AppBreakpoints.ofWidth(600), AppWindowSize.medium);
      expect(AppBreakpoints.ofWidth(839), AppWindowSize.medium);
      expect(AppBreakpoints.ofWidth(840), AppWindowSize.expanded);
      expect(AppBreakpoints.ofWidth(1199), AppWindowSize.expanded);
      expect(AppBreakpoints.ofWidth(1200), AppWindowSize.large);
      expect(AppBreakpoints.ofWidth(1599), AppWindowSize.large);
      expect(AppBreakpoints.ofWidth(1600), AppWindowSize.extraLarge);
    });
  });

  group('motion tokens', () {
    test(
      'baseline: expressive spatial fast is damping 0.6 / stiffness 800',
      () {
        final fast = MotionTokens.expressive.spatialFast;
        // Token identity: the expressive set wires straight to AppMotion.
        expect(fast, same(AppMotion.expressiveSpatialFast));
        // Params are inspectable via motor, so pin the values themselves.
        final spring = fast as MaterialSpringMotion;
        expect(spring.damping, 0.6);
        expect(spring.stiffness, 800);
        expect(spring.description.stiffness, 800);
        expect(spring.description.mass, 1);
        expect(MotionTokens.expressive.reduced, isFalse);

        // The standard (reduced-motion) counterpart, pinned alongside.
        final standard = MotionTokens.standard.spatialFast;
        expect(standard, same(AppMotion.standardSpatialFast));
        final standardSpring = standard as MaterialSpringMotion;
        expect(standardSpring.damping, 0.9);
        expect(standardSpring.stiffness, 1400);
        expect(MotionTokens.standard.reduced, isTrue);
      },
    );
  });

  group('streak replay', () {
    // 2026-11-16 is a Monday; 2026-11-22 is a Sunday.
    final today = DateTime(2026, 11, 22);
    final start = DateTime(2026, 11, 16);

    StreakResult replay(
      Set<String> checkins, {
      DateTime? startDate,
      DateTime? asOf,
    }) {
      return replayStreak(
        schedule: const HabitSchedule.daily(),
        checkins: checkins,
        today: asOf ?? today,
        startDate: startDate ?? start,
      );
    }

    test('baseline: replayStreak empty history is zero', () {
      final r = replay({});
      expect(r.currentStreak, 0);
      expect(r.bestStreak, 0);
      expect(r.tokens, 0);
      expect(r.completedDays, 0);
      expect(r.frozenDates, isEmpty);
      expect(r.earnEvents, isEmpty);
    });

    test('baseline: replayStreak counts a run and earns a token at 7', () {
      final r = replay({
        '2026-11-16',
        '2026-11-17',
        '2026-11-18',
        '2026-11-19',
        '2026-11-20',
        '2026-11-21',
        '2026-11-22',
      });
      expect(r.currentStreak, 7);
      expect(r.bestStreak, 7);
      expect(r.tokens, 1);
      expect(r.earnEvents, {'2026-11-22'});
      expect(r.completedDays, 7);
    });

    test('baseline: replayStreak freeze bridges one missed day', () {
      final r = replay(
        {
          '2026-11-10',
          '2026-11-11',
          '2026-11-12',
          '2026-11-13',
          '2026-11-14',
          '2026-11-15',
          '2026-11-16',
          // 2026-11-17 missed -> frozen with the token earned on day 7.
          '2026-11-18',
          '2026-11-19',
        },
        startDate: DateTime(2026, 11, 10),
        asOf: DateTime(2026, 11, 19),
      );
      expect(r.frozenDates, {'2026-11-17'});
      expect(r.tokens, 0);
      expect(r.currentStreak, 10);
      expect(r.bestStreak, 10);
      expect(r.completedDays, 9);
    });

    test('baseline: replayStreak missed day with no tokens resets', () {
      // Mon–Wed checked, Thu missed, Fri–Sun checked.
      final r = replay({
        '2026-11-16',
        '2026-11-17',
        '2026-11-18',
        '2026-11-20',
        '2026-11-21',
        '2026-11-22',
      });
      expect(r.currentStreak, 3);
      expect(r.bestStreak, 3);
      expect(r.tokens, 0);
      expect(r.frozenDates, isEmpty);
    });
  });
}
