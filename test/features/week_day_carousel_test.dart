import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/motion/app_motion.dart';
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

  testWidgets('reduced motion jumps to the selected week instead of sliding', (
    tester,
  ) async {
    Widget tree(DateTime day) => ProviderScope(
      overrides: [
        motionTokensProvider.overrideWithValue(MotionTokens.standard),
      ],
      child: MaterialApp(
        home: M3ETheme(
          data: M3EThemeData.light(),
          child: MotionScope(
            child: Scaffold(
              body: Material(
                child: WeekDayCarousel(
                  selectedDay: day,
                  firstWeekday: DateTime.monday,
                  onSelect: (_) {},
                  hasActivity: (_) => false,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(tree(DateTime(2026, 11, 29)));
    await tester.pump();
    // Rebuild for a week three pages away; a jump shows it on the next frame.
    await tester.pumpWidget(tree(DateTime(2026, 12, 20)));
    await tester.pump();
    expect(find.text('20'), findsOneWidget);
  });
}
