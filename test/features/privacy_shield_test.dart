import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/features/lock/privacy_shield.dart';

void main() {
  testWidgets('dark opaque cover in task changer, not app content', (
    tester,
  ) async {
    await tester.pumpWidget(
      M3ETheme(
        data: M3EThemeData.light(),
        child: const MaterialApp(
          home: PrivacyShield(child: Text('secret-content')),
        ),
      ),
    );

    final cover = find.descendant(
      of: find.byType(PrivacyShield),
      matching: find.byType(ColoredBox),
    );
    // No cover while visible.
    expect(cover, findsNothing);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    final box = tester.widget<ColoredBox>(cover);
    expect(box.color.a, 1.0); // fully opaque — nothing shows through
    // app content is not removed, just covered
    expect(find.text('secret-content'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(cover, findsNothing);
  });
}
