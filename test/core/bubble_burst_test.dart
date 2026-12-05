import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/motion/motion_scheme_provider.dart';
import 'package:nowpill/core/widgets/check_pill.dart';

/// Bubbly check-off: checking a pill fires a short bubble burst; reduced
/// motion (and unchecking) never does.
void main() {
  Widget wrap(Widget child, {bool osReduced = false}) {
    return ProviderScope(
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: osReduced),
          child: M3ETheme(
            data: M3EThemeData.light(),
            child: MotionScope(child: child),
          ),
        ),
      ),
    );
  }

  Widget harness({bool osReduced = false}) {
    var checked = false;
    return wrap(
      StatefulBuilder(
        builder: (context, setState) => Center(
          child: CheckPill(
            checked: checked,
            semanticLabel: 'pill',
            onChanged: (v) => setState(() => checked = v),
          ),
        ),
      ),
      osReduced: osReduced,
    );
  }

  final burstPaint = find.byKey(const ValueKey('bubble-burst-paint'));

  testWidgets('checking fires a burst that settles away', (tester) async {
    await tester.pumpWidget(harness());
    await tester.pump();
    expect(burstPaint, findsNothing);

    await tester.tap(find.bySemanticsLabel('pill'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(burstPaint, findsOneWidget);

    // The burst is a short pop, not a loop: it is gone once settled.
    await tester.pump(const Duration(seconds: 2));
    expect(burstPaint, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no burst under reduced motion', (tester) async {
    await tester.pumpWidget(harness(osReduced: true));
    await tester.pump();

    await tester.tap(find.bySemanticsLabel('pill'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(burstPaint, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
