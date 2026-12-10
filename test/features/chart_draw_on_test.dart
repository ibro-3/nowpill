import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/motion/app_motion.dart';
import 'package:nowpill/core/motion/motion_scheme_provider.dart';
import 'package:nowpill/core/widgets/spring_draw_on.dart';
import 'package:nowpill/domain/stats_engine.dart';
import 'package:nowpill/features/stats/widgets/completion_row.dart';
import 'package:nowpill/features/stats/widgets/trend_chart.dart';
import 'package:nowpill/features/stats/widgets/weekly_bars.dart';

import '../helpers/test_localizations.dart';

/// Chart draw-on: one spring progress primitive shared by the stats charts.
/// Geometry only, clamped to 1.0, and no ticker under reduced motion.
void main() {
  Widget wrap(Widget child, {MotionTokens tokens = MotionTokens.expressive}) {
    return ProviderScope(
      overrides: [motionTokensProvider.overrideWithValue(tokens)],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: MediaQuery(
          data: const MediaQueryData(),
          child: M3ETheme(
            data: M3EThemeData.light(),
            child: MotionScope(child: Center(child: child)),
          ),
        ),
      ),
    );
  }

  List<DayCount> trendData() => [
    for (var i = 0; i < 30; i++)
      DayCount(
        day: DateTime(2026, 1, 1).add(Duration(days: i)),
        habitCheckins: i % 4,
      ),
  ];

  List<WeekSummary> weekData() => [
    for (var i = 0; i < 8; i++)
      WeekSummary(
        weekStart: DateTime(2026, 1, 5).add(Duration(days: 7 * i)),
        habitCheckins: i + 1,
      ),
  ];

  testWidgets('SpringDrawOn springs from 0 and settles at 1', (tester) async {
    final seen = <double>[];
    await tester.pumpWidget(
      wrap(
        SpringDrawOn(
          child: const SizedBox.shrink(),
          progressBuilder: (context, progress, child) {
            seen.add(progress);
            return child;
          },
        ),
      ),
    );

    // First frame: nothing drawn yet.
    expect(seen.last, 0);

    await tester.pump(const Duration(milliseconds: 100));
    final mid = seen.last;
    expect(mid, greaterThan(0), reason: 'the spring should be in flight');
    expect(mid, lessThanOrEqualTo(1), reason: 'progress is clamped');

    await tester.pump(const Duration(milliseconds: 1500));
    expect(seen.last, closeTo(1, 0.001));
  });

  testWidgets('SpringDrawOn reports 1.0 immediately under reduced motion', (
    tester,
  ) async {
    final seen = <double>[];
    await tester.pumpWidget(
      wrap(
        SpringDrawOn(
          child: const SizedBox.shrink(),
          progressBuilder: (context, progress, child) {
            seen.add(progress);
            return child;
          },
        ),
        tokens: MotionTokens.standard,
      ),
    );

    expect(seen.single, 1.0);
    await tester.pump(const Duration(milliseconds: 500));
    expect(seen.last, 1.0);
  });

  testWidgets('rapid data changes retarget without restarting the draw', (
    tester,
  ) async {
    final seen = <double>[];
    Widget tree(String label) => wrap(
      SpringDrawOn(
        child: Text(label),
        progressBuilder: (context, progress, child) {
          seen.add(progress);
          return child;
        },
      ),
    );

    await tester.pumpWidget(tree('first'));
    await tester.pump(const Duration(milliseconds: 80));
    final before = seen.last;
    expect(before, greaterThan(0));

    // New data arrives mid-flight, twice.
    await tester.pumpWidget(tree('second'));
    final afterFirst = seen.last;
    await tester.pumpWidget(tree('third'));
    final afterSecond = seen.last;

    // Retarget keeps the live value: no snap back to 0, no restart.
    expect(afterFirst, closeTo(before, 1e-6));
    expect(afterSecond, closeTo(before, 1e-6));

    await tester.pump(const Duration(milliseconds: 1500));
    expect(seen.last, closeTo(1, 0.001));
  });

  testWidgets('TrendChart draws its line left to right', (tester) async {
    await tester.pumpWidget(
      wrap(
        SizedBox(
          width: 600,
          height: 400,
          child: TrendChart(trend: trendData()),
        ),
      ),
    );

    List<FlSpot> spots() => tester
        .widget<LineChart>(find.byType(LineChart))
        .data
        .lineBarsData
        .single
        .spots;

    // First frame: no path yet.
    expect(spots(), isEmpty);

    await tester.pump(const Duration(milliseconds: 120));
    final partial = spots();
    expect(partial, isNotEmpty);
    expect(partial.length, lessThan(30));
    // The drawn prefix starts at the left edge and is ordered.
    expect(partial.first.x, 0);
    expect(partial.last.x, lessThan(29));
    for (var i = 1; i < partial.length; i++) {
      expect(partial[i].x, greaterThanOrEqualTo(partial[i - 1].x));
    }

    await tester.pump(const Duration(milliseconds: 1500));
    expect(spots().length, 30);
  });

  testWidgets('reduced motion renders the full trend line immediately', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        SizedBox(
          width: 600,
          height: 400,
          child: TrendChart(trend: trendData()),
        ),
        tokens: MotionTokens.standard,
      ),
    );

    final spots = tester
        .widget<LineChart>(find.byType(LineChart))
        .data
        .lineBarsData
        .single
        .spots;
    expect(spots.length, 30);
  });

  testWidgets('WeeklyBars grow from the baseline', (tester) async {
    await tester.pumpWidget(
      wrap(
        SizedBox(
          width: 600,
          height: 400,
          child: WeeklyBars(
            weeks: weekData(),
            thisWeekTotal: 8,
            lastWeekTotal: 4,
          ),
        ),
      ),
    );

    List<BarChartGroupData> groups() =>
        tester.widget<BarChart>(find.byType(BarChart)).data.barGroups;

    // First frame: bars have no height.
    expect(groups().first.barRods.first.toY, 0);
    expect(groups().first.barRods.first.rodStackItems.first.toY, 0);

    await tester.pump(const Duration(milliseconds: 120));
    final mid = groups();
    expect(mid.first.barRods.first.toY, greaterThan(0));
    expect(mid.first.barRods.first.toY, lessThan(2));

    await tester.pump(const Duration(milliseconds: 1500));
    expect(groups()[1].barRods.first.toY, closeTo(2, 0.001));
  });

  testWidgets('CompletionRow bar draws on from the baseline', (tester) async {
    await tester.pumpWidget(
      wrap(
        const SizedBox(
          width: 400,
          child: CompletionRow(
            label: 'Read',
            percent: 80,
            color: Color(0xFF5B8DEF),
          ),
        ),
      ),
    );

    double? barValue() => tester
        .widget<M3EProgressIndicator>(find.byType(M3EProgressIndicator))
        .value;

    expect(barValue(), 0);
    await tester.pump(const Duration(milliseconds: 120));
    final mid = barValue()!;
    expect(mid, greaterThan(0));
    expect(mid, lessThan(0.8));

    await tester.pump(const Duration(milliseconds: 1500));
    expect(barValue(), closeTo(0.8, 0.001));
  });
}
