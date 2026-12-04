import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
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
}
