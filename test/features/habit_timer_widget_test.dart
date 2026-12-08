import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/features/runner/widgets/habit_timer_card.dart';

import '../helpers/test_localizations.dart';

void main() {
  late SemanticsHandle semanticsHandle;

  Future<void> pumpCard(WidgetTester tester) async {
    semanticsHandle = tester.ensureSemantics();
    // Expanded width so all three mode segments are visible (the group
    // scrolls on compact widths).
    tester.view.physicalSize = const Size(800, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: M3ETheme(
          data: M3EThemeData.light(),
          child: const Scaffold(
            body: SingleChildScrollView(child: HabitTimerCard()),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('counts down while running and holds while paused', (
    tester,
  ) async {
    await pumpCard(tester);
    await tester.tap(find.text('Focus timer').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('10:00'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Start timer'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('09:58'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Pause timer'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('09:58'), findsOneWidget);
    semanticsHandle.dispose();
  });

  testWidgets('pomodoro mode shows the focus phase', (tester) async {
    await pumpCard(tester);
    await tester.tap(find.text('Focus timer').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('Pomodoro').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Focus'), findsOneWidget);
    expect(find.text('25:00'), findsOneWidget);
    semanticsHandle.dispose();
  });
}
