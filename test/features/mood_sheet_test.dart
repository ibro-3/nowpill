import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/features/habits/mood_sheet.dart';

import '../helpers/test_localizations.dart';

void main() {
  late int? result;

  Future<void> open(WidgetTester tester, {int? currentMood}) async {
    result = -1;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: M3ETheme(
          data: M3EThemeData.light(),
          child: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: M3EButton(
                  onPressed: () async {
                    result = await showMoodDialog(
                      context,
                      currentMood: currentMood,
                    );
                  },
                  label: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('clear is offered only for an existing mood', (tester) async {
    await open(tester);
    expect(find.text('Clear mood'), findsNothing);
  });

  testWidgets('picking a mood returns it', (tester) async {
    await open(tester, currentMood: 3);
    expect(find.text('Clear mood'), findsOneWidget);
    await tester.tap(find.byIcon(M3EIcons.sentiment_very_satisfied));
    await tester.pumpAndSettle();
    expect(result, 5);
  });

  testWidgets('clear returns 0', (tester) async {
    await open(tester, currentMood: 3);
    await tester.tap(find.text('Clear mood'));
    await tester.pumpAndSettle();
    expect(result, 0);
  });

  testWidgets('cancel returns null', (tester) async {
    await open(tester, currentMood: 3);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });
}
