import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/widgets/focusable_card.dart';

void main() {
  testWidgets('Enter activates a focused card once', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: M3ETheme(
          data: M3EThemeData.light(),
          child: AppFocusableCard(
            autofocus: true,
            onActivate: () => taps++,
            child: const SizedBox(width: 120, height: 48),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(taps, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(taps, 2);
  });

  testWidgets('non-activation keys are ignored', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: M3ETheme(
          data: M3EThemeData.light(),
          child: AppFocusableCard(
            autofocus: true,
            onActivate: () => taps++,
            child: const SizedBox(width: 120, height: 48),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.pump();
    expect(taps, 0);
  });
}
