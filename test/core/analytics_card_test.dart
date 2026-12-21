import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/widgets/analytics_card.dart';

void main() {
  testWidgets('renders icon, title, header slot and content', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: M3ETheme(
          data: M3EThemeData.light(),
          child: const Scaffold(
            body: AnalyticsCard(
              title: 'Weekly activity',
              icon: M3EIcons.insights,
              header: Icon(M3EIcons.chevron_right),
              child: Text('chart'),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Weekly activity'), findsOneWidget);
    expect(find.byIcon(M3EIcons.insights), findsOneWidget);
    expect(find.byIcon(M3EIcons.chevron_right), findsOneWidget);
    expect(find.text('chart'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without a header it still lays out', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: M3ETheme(
          data: M3EThemeData.light(),
          child: const Scaffold(
            body: AnalyticsCard(
              title: 'Trend',
              icon: M3EIcons.insights,
              child: Text('body'),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Trend'), findsOneWidget);
    expect(find.text('body'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
