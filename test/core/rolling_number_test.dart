import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/core/motion/app_motion.dart';
import 'package:nowpill/core/motion/motion_scheme_provider.dart';
import 'package:nowpill/core/widgets/rolling_number.dart';

/// The rolling number is the odometer generalized out of the streak display:
/// it rolls the old numeral out and the new one in on a spatial spring, never
/// rolls on its first frame, announces the final value (never a mid-roll
/// frame), and snaps under reduced motion.
void main() {
  const style = TextStyle(fontSize: 20);
  const incomingKey = Key('rolling-number-incoming');
  const outgoingKey = Key('rolling-number-outgoing');

  Widget wrap(Widget child, {MotionTokens tokens = MotionTokens.expressive}) {
    return ProviderScope(
      overrides: [motionTokensProvider.overrideWithValue(tokens)],
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: MotionScope(child: Center(child: child)),
        ),
      ),
    );
  }

  FractionalTranslation translation(WidgetTester tester, Key key) =>
      tester.widget<FractionalTranslation>(find.byKey(key));

  double opacityOf(WidgetTester tester, Key key) => tester
      .widget<Opacity>(
        find.descendant(of: find.byKey(key), matching: find.byType(Opacity)),
      )
      .opacity;

  testWidgets('first frame shows the value without rolling', (tester) async {
    await tester.pumpWidget(
      wrap(
        const RollingNumber(value: 7, style: style, semanticsLabel: 'Streak 7'),
      ),
    );

    expect(translation(tester, incomingKey).translation, Offset.zero);
    expect(opacityOf(tester, incomingKey), 1);
    expect(opacityOf(tester, outgoingKey), 0);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a higher value rolls up: old out, new in', (tester) async {
    await tester.pumpWidget(wrap(const RollingNumber(value: 3, style: style)));
    await tester.pumpWidget(wrap(const RollingNumber(value: 4, style: style)));
    await tester.pump(const Duration(milliseconds: 60));

    expect(tester.hasRunningAnimations, isTrue);
    // Forward: the old digit slides up, the new one rises from below.
    expect(translation(tester, outgoingKey).translation.dy, lessThan(0));
    expect(translation(tester, incomingKey).translation.dy, greaterThan(0));
    expect(opacityOf(tester, incomingKey), inExclusiveRange(0, 1));

    await tester.pump(const Duration(milliseconds: 2000));
    expect(translation(tester, incomingKey).translation.dy, closeTo(0, 0.01));
    expect(opacityOf(tester, incomingKey), closeTo(1, 0.01));
  });

  testWidgets('a lower value rolls down: direction reverses', (tester) async {
    await tester.pumpWidget(wrap(const RollingNumber(value: 4, style: style)));
    await tester.pumpWidget(wrap(const RollingNumber(value: 3, style: style)));
    await tester.pump(const Duration(milliseconds: 60));

    // Backward: the old digit slides down, the new one drops from above.
    expect(translation(tester, outgoingKey).translation.dy, greaterThan(0));
    expect(translation(tester, incomingKey).translation.dy, lessThan(0));

    await tester.pump(const Duration(milliseconds: 2000));
    expect(translation(tester, incomingKey).translation.dy, closeTo(0, 0.01));
  });

  testWidgets('semantics announce the final value while rolling', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      wrap(
        const RollingNumber(value: 3, style: style, semanticsLabel: 'Streak 3'),
      ),
    );
    await tester.pumpWidget(
      wrap(
        const RollingNumber(value: 4, style: style, semanticsLabel: 'Streak 4'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 60));

    expect(find.bySemanticsLabel('Streak 4'), findsOneWidget);
    expect(find.bySemanticsLabel('Streak 3'), findsNothing);
    handle.dispose();
  });

  testWidgets('reduced motion snaps to the new value', (tester) async {
    await tester.pumpWidget(
      wrap(
        const RollingNumber(value: 3, style: style),
        tokens: MotionTokens.standard,
      ),
    );
    await tester.pumpWidget(
      wrap(
        const RollingNumber(value: 9, style: style),
        tokens: MotionTokens.standard,
      ),
    );
    await tester.pump();

    expect(find.byKey(incomingKey), findsNothing);
    expect(find.byKey(outgoingKey), findsNothing);
    expect(find.text('9'), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('formatter drives the display and default semantics', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      wrap(RollingNumber(value: 42, style: style, formatter: (v) => '$v%')),
    );

    expect(find.text('42%'), findsWidgets);
    expect(find.bySemanticsLabel('42%'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('an explicit semantics label wins over the formatter', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      wrap(
        RollingNumber(
          value: 42,
          style: style,
          formatter: (v) => '$v%',
          semanticsLabel: 'Score 42',
        ),
      ),
    );

    expect(find.bySemanticsLabel('Score 42'), findsOneWidget);
    expect(find.bySemanticsLabel('42%'), findsNothing);
    handle.dispose();
  });

  testWidgets('rapid retargets settle on the last value', (tester) async {
    await tester.pumpWidget(wrap(const RollingNumber(value: 0, style: style)));
    for (final value in [1, 2, 9]) {
      await tester.pumpWidget(wrap(RollingNumber(value: value, style: style)));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pump(const Duration(milliseconds: 2000));

    expect(tester.takeException(), isNull);
    expect(
      tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(incomingKey),
              matching: find.byType(Text),
            ),
          )
          .data,
      '9',
    );
    expect(translation(tester, incomingKey).translation.dy, closeTo(0, 0.01));
  });
}
