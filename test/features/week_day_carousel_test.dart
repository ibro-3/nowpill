import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/motion/motion_scheme_provider.dart';
import 'package:nowpill/features/today/widgets/week_day_carousel.dart';

void main() {
  testWidgets('carousel shows 7 days and reports the tapped day', (
    tester,
  ) async {
    DateTime? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: M3ETheme(
          data: M3EThemeData.light(),
          child: Scaffold(
            body: Material(
              child: WeekDayCarousel(
                selectedDay: DateTime(2026, 11, 29),
                firstWeekday: DateTime.monday,
                onSelect: (day) => picked = day,
                hasActivity: (_) => false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(WeekDayChip), findsNWidgets(7));
    await tester.tap(find.text('29').first);
    expect(picked, DateTime(2026, 11, 29));
  });

  Widget carouselApp(DateTime selectedDay, {bool osReduced = false}) {
    return ProviderScope(
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: osReduced),
          child: M3ETheme(
            data: M3EThemeData.light(),
            child: MotionScope(
              child: Scaffold(
                body: Material(
                  child: WeekDayCarousel(
                    selectedDay: selectedDay,
                    firstWeekday: DateTime.monday,
                    onSelect: (_) {},
                    hasActivity: (_) => false,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets(
    'external day change springs to the new week (no fixed-duration curve)',
    (tester) async {
      // 2026-11-29 is a Sunday; two weeks on is the week of Mon 2026-12-07,
      // whose Sunday chip reads 13.
      await tester.pumpWidget(carouselApp(DateTime(2026, 11, 29)));
      await tester.pump();
      expect(find.text('29'), findsOneWidget);

      await tester.pumpWidget(carouselApp(DateTime(2026, 12, 13)));
      // The spring has not settled on the target week yet (no jump in the
      // pumpWidget frame). NB: previously a build-time motion re-set
      // restarted the simulation clock each build, which kept the flight
      // observably mid-air for one extra pump; the spring now runs
      // uninterrupted from animateTo, so this asserts the pre-tick frame.
      expect(find.text('13'), findsNothing);

      await tester.pumpAndSettle();
      expect(find.text('13'), findsOneWidget);
      expect(find.text('29'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('reduced motion jumps straight to the new week', (tester) async {
    await tester.pumpWidget(
      carouselApp(DateTime(2026, 11, 29), osReduced: true),
    );
    await tester.pump();
    expect(find.text('29'), findsOneWidget);

    await tester.pumpWidget(
      carouselApp(DateTime(2026, 12, 13), osReduced: true),
    );
    await tester.pump();
    // Instant: already on the target week after a single frame.
    expect(find.text('13'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
