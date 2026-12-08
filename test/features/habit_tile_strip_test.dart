import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/motion/motion_scheme_provider.dart';
import 'package:nowpill/core/theme/app_surfaces.dart';
import 'package:nowpill/core/widgets/habit_tile_strip.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/habit_schedule.dart';

import '../helpers/test_localizations.dart';

/// A fixed Sunday so the default (Monday-start) 5-week window is exactly the
/// last 35 elapsed days: the week containing [_today] ends on [_today].
final DateTime _today = DateTime(2026, 12, 6); // Sunday
final DateTime _start = DateTime(2026, 9, 1);
const Color _accent = Color(0xFF5B8DEF);

void main() {
  Widget wrap(Widget child, {bool reduced = false, double textScale = 1}) {
    return ProviderScope(
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: MediaQuery(
          data: MediaQueryData(
            disableAnimations: reduced,
            textScaler: TextScaler.linear(textScale),
          ),
          child: M3ETheme(
            data: M3EThemeData.light(),
            child: MotionScope(child: child),
          ),
        ),
      ),
    );
  }

  HabitTileStrip strip({
    Map<String, double> amounts = const {},
    Set<String> checkins = const {},
    double? targetAmount,
    Set<String> frozenDates = const {},
    Set<String> skippedDates = const {},
    Set<String> pausedDates = const {},
    int firstWeekday = DateTime.monday,
  }) {
    return HabitTileStrip(
      schedule: const HabitSchedule.daily(),
      today: _today,
      startDate: _start,
      checkins: checkins,
      frozenDates: frozenDates,
      amounts: amounts,
      targetAmount: targetAmount,
      skippedDates: skippedDates,
      pausedDates: pausedDates,
      habitName: 'Read',
      color: _accent,
      firstWeekday: firstWeekday,
    );
  }

  Future<void> pumpStrip(
    WidgetTester tester,
    Widget child, {
    double surfaceWidth = 800,
    double stripWidth = 400,
    bool reduced = false,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = Size(surfaceWidth, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrap(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: stripWidth, child: child),
        ),
        reduced: reduced,
        textScale: textScale,
      ),
    );
    await tester.pump();
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  Color tileColor(WidgetTester tester, DateTime day) {
    final container = tester.widget<Container>(
      find.byKey(ValueKey('habit-tile-${formatDate(day)}')),
    );
    return (container.decoration! as BoxDecoration).color!;
  }

  testWidgets(
    'tile strip: measurable 50% day renders a mid shade distinct from empty and full',
    (tester) async {
      final yesterday = _today.subtract(const Duration(days: 1));
      final emptyDay = _today.subtract(const Duration(days: 2));
      await pumpStrip(
        tester,
        strip(
          checkins: {formatDate(_today), formatDate(yesterday)},
          amounts: {formatDate(_today): 50, formatDate(yesterday): 100},
          targetAmount: 100,
        ),
      );

      expect(find.bySemanticsLabel('Read: 1 of last 35 days'), findsOneWidget);
      final partial = tileColor(tester, _today);
      final full = tileColor(tester, yesterday);
      final empty = tileColor(tester, emptyDay);
      expect(partial, isNot(full), reason: '50% must differ from full');
      expect(partial, isNot(empty), reason: '50% must differ from empty');
      expect(full, isNot(empty));
      // Decoration only: no text or icons ride on the tiles.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('habit-tile-strip')),
          matching: find.byType(Text),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('habit-tile-strip')),
          matching: find.byWidgetPredicate((w) => w is Icon),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await cleanup(tester);
    },
  );

  testWidgets(
    'tile strip at 320dp/2x text does not overflow and keeps one semantics node',
    (tester) async {
      await pumpStrip(
        tester,
        strip(
          checkins: {formatDate(_today)},
          amounts: {formatDate(_today): 50},
          targetAmount: 100,
        ),
        surfaceWidth: 320,
        stripWidth: 320,
        textScale: 2,
      );

      expect(tester.takeException(), isNull);
      expect(find.bySemanticsLabel('Read: 0 of last 35 days'), findsOneWidget);
      // The one summary node above is the strip's only semantics node: no
      // nested Semantics widgets exist inside it (tiles are excluded).
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('habit-tile-strip')),
          matching: find.byType(Semantics),
        ),
        findsNothing,
      );
      await cleanup(tester);

      // Below 320dp container width the strip drops to 3 weeks (21 tiles)
      // instead of shrinking tiles under 4dp.
      await pumpStrip(
        tester,
        strip(checkins: {formatDate(_today)}),
        surfaceWidth: 300,
        stripWidth: 300,
      );
      final tiles = find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('habit-tile-') &&
            !(w.key! as ValueKey<String>).value.endsWith('-dot'),
      );
      expect(tester.widgetList(tiles).length, 21);
      expect(tester.takeException(), isNull);
      await cleanup(tester);
    },
  );

  testWidgets('rapid amount changes retarget without stacked tickers', (
    tester,
  ) async {
    final amounts = ValueNotifier<double>(0);
    addTearDown(amounts.dispose);
    await pumpStrip(
      tester,
      ValueListenableBuilder<double>(
        valueListenable: amounts,
        builder: (context, value, _) => strip(
          checkins: {formatDate(_today)},
          amounts: {formatDate(_today): value},
          targetAmount: 100,
        ),
      ),
    );

    for (final value in [20.0, 40.0, 60.0, 80.0, 100.0]) {
      amounts.value = value;
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final scheme = M3ETheme.of(tester.element(find.byType(HabitTileStrip)))
        .colorScheme;
    final expected = AppSurfaces.fill(scheme, _accent);
    final actual = tileColor(tester, _today);
    expect(actual.r, closeTo(expected.r, 0.01));
    expect(actual.g, closeTo(expected.g, 0.01));
    expect(actual.b, closeTo(expected.b, 0.01));
    expect(actual.a, closeTo(expected.a, 0.01));
    await cleanup(tester);
  });

  testWidgets(
    'tile strip: frozen, skipped and paused use shape not color alone',
    (tester) async {
      final doneDay = _today.subtract(const Duration(days: 1));
      final frozenDay = _today.subtract(const Duration(days: 2));
      final skippedDay = _today.subtract(const Duration(days: 3));
      final pausedDay = _today.subtract(const Duration(days: 4));
      await pumpStrip(
        tester,
        strip(
          checkins: {formatDate(doneDay)},
          frozenDates: {formatDate(frozenDay)},
          skippedDates: {formatDate(skippedDay)},
          pausedDates: {formatDate(pausedDay)},
        ),
      );

      // Frozen tiles are smaller squares than a completed full tile.
      final frozenSize = tester
          .renderObject<RenderBox>(
            find.byKey(ValueKey('habit-tile-${formatDate(frozenDay)}')),
          )
          .size;
      final doneSize = tester
          .renderObject<RenderBox>(
            find.byKey(ValueKey('habit-tile-${formatDate(doneDay)}')),
          )
          .size;
      expect(frozenSize.width, lessThan(doneSize.width));

      // Skipped tiles carry a centered dot shape.
      final dot = tester.widget<Container>(
        find.byKey(ValueKey('habit-tile-${formatDate(skippedDay)}-dot')),
      );
      expect((dot.decoration! as BoxDecoration).shape, BoxShape.circle);

      // Paused tiles are hollow outlines.
      final paused = tester.widget<Container>(
        find.byKey(ValueKey('habit-tile-${formatDate(pausedDay)}')),
      );
      final pausedDecoration = paused.decoration! as BoxDecoration;
      expect(pausedDecoration.border, isNotNull);
      expect(pausedDecoration.color, const Color(0x00000000));

      expect(tester.takeException(), isNull);
      await cleanup(tester);
    },
  );

  testWidgets('tile strip rows follow the locale week start', (tester) async {
    final yesterday = _today.subtract(const Duration(days: 1));

    await pumpStrip(
      tester,
      strip(checkins: {formatDate(_today), formatDate(yesterday)}),
    );
    // Monday-start: Sunday (today) is the bottom row, Saturday above it.
    final mondayToday = tester.getTopLeft(
      find.byKey(ValueKey('habit-tile-${formatDate(_today)}')),
    );
    final mondayYesterday = tester.getTopLeft(
      find.byKey(ValueKey('habit-tile-${formatDate(yesterday)}')),
    );
    expect(mondayToday.dy, greaterThan(mondayYesterday.dy));

    await tester.pumpWidget(
      wrap(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            child: strip(
              checkins: {formatDate(_today), formatDate(yesterday)},
              firstWeekday: DateTime.sunday,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    // Sunday-start: Sunday (today) is the top row, Saturday the bottom row.
    final sundayToday = tester.getTopLeft(
      find.byKey(ValueKey('habit-tile-${formatDate(_today)}')),
    );
    final sundayYesterday = tester.getTopLeft(
      find.byKey(ValueKey('habit-tile-${formatDate(yesterday)}')),
    );
    expect(sundayToday.dy, lessThan(sundayYesterday.dy));
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  testWidgets('tile strip under reduced motion shows no scale pop on change', (
    tester,
  ) async {
    final amounts = ValueNotifier<double>(20);
    addTearDown(amounts.dispose);
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrap(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            child: ValueListenableBuilder<double>(
              valueListenable: amounts,
              builder: (context, value, _) => strip(
                checkins: {formatDate(_today)},
                amounts: {formatDate(_today): value},
                targetAmount: 100,
              ),
            ),
          ),
        ),
        reduced: true,
      ),
    );
    await tester.pump();

    amounts.value = 80;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));

    final transform = tester.widget<Transform>(
      find
          .ancestor(
            of: find.byKey(ValueKey('habit-tile-${formatDate(_today)}')),
            matching: find.byType(Transform),
          )
          .first,
    );
    expect(transform.transform.storage[0], closeTo(1.0, 0.001));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  test('window is 35 consecutive calendar days across a spring-forward', () {
    // Sunday 2026-03-15: the Monday-start trailing 5-week window spans
    // the US spring-forward Sunday 2026-03-08. Expected sequence is
    // built with UTC arithmetic, so the assertion pins consecutive
    // calendar days under any local clock (incl. UTC CI), not a
    // wall-clock-dependent rendering in a DST zone.
    final days = habitTileStripWindowDays(
      today: DateTime(2026, 3, 15),
      weeks: 5,
      firstWeekday: DateTime.monday,
    );

    final keys = days.map(formatDate).toList();
    final utcStart = DateTime.utc(2026, 2, 9);
    final expected = [
      for (var i = 0; i < 35; i++) formatDate(utcStart.add(Duration(days: i))),
    ];
    expect(keys, expected);
    expect(keys.toSet(), hasLength(35));
    // The transition Sunday must be present (Duration arithmetic dropped
    // it in DST zones, substituting the day before the window).
    expect(keys, contains('2026-03-08'));
    expect(keys.first, '2026-02-09');
    expect(keys.last, '2026-03-15');
  });
}
