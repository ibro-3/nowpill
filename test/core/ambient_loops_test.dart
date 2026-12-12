import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/core/motion/ambient_loops.dart';
import 'package:nowpill/core/motion/motion_scheme_provider.dart';

/// Ambient loops are continuous, time-based motion: they animate while their
/// trigger is active and freeze at the static frame under reduced motion.
void main() {
  Widget wrap(Widget child, {bool reduced = false}) {
    return ProviderScope(
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: MotionScope(child: Center(child: child)),
        ),
      ),
    );
  }

  /// The first matrix entry distinguishes frames for both a rotation (cos of
  /// the angle) and a scale (the scale itself).
  Future<(double, double)> sample3s(WidgetTester tester, Widget widget) async {
    final before = await _firstEntryAfter(tester, widget, Duration.zero);
    final after = await _firstEntryAfter(
      tester,
      widget,
      const Duration(seconds: 3),
    );
    return (before, after);
  }

  testWidgets(
    'SlowSpin rotates while active and freezes under reduced motion',
    (tester) async {
      const spin = SlowSpin(
        active: true,
        child: SizedBox(width: 20, height: 20),
      );

      final (animatedBefore, animatedAfter) = await sample3s(
        tester,
        wrap(spin),
      );
      expect(
        animatedAfter,
        isNot(closeTo(animatedBefore, 1e-9)),
        reason: 'an active spin must keep rotating',
      );

      final (frozenBefore, frozenAfter) = await sample3s(
        tester,
        wrap(spin, reduced: true),
      );
      expect(
        frozenAfter,
        closeTo(frozenBefore, 1e-9),
        reason: 'reduced motion must freeze the spin',
      );
    },
  );

  testWidgets('reduced motion leaves no ticker running', (tester) async {
    await tester.pumpWidget(
      wrap(
        const SlowSpin(active: true, child: SizedBox(width: 20, height: 20)),
        reduced: true,
      ),
    );
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets(
    'FlamePulse scales while active and freezes under reduced motion',
    (tester) async {
      const flame = FlamePulse(
        active: true,
        child: SizedBox(width: 20, height: 20),
      );

      final (animatedBefore, animatedAfter) = await sample3s(
        tester,
        wrap(flame),
      );
      expect(
        animatedAfter,
        isNot(closeTo(animatedBefore, 1e-9)),
        reason: 'an active flame must keep pulsing',
      );

      final (frozenBefore, frozenAfter) = await sample3s(
        tester,
        wrap(flame, reduced: true),
      );
      expect(
        frozenAfter,
        closeTo(frozenBefore, 1e-9),
        reason: 'reduced motion must freeze the pulse',
      );
      expect(
        frozenAfter,
        closeTo(1.0, 1e-9),
        reason: 'the flame rests at its neutral scale',
      );
    },
  );
}

Future<double> _firstEntryAfter(
  WidgetTester tester,
  Widget widget,
  Duration elapsed,
) async {
  await tester.pumpWidget(widget);
  // Let the post-frame apply start/reset the clock, then take the first tick
  // so the ticker has a start timestamp to measure [elapsed] from.
  await tester.pump();
  await tester.pump(elapsed);
  return tester.widget<Transform>(find.byType(Transform)).transform.storage[0];
}
