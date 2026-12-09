import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/core/motion/motion_scheme_provider.dart';
import 'package:nowpill/core/motion/shared_axis_switcher.dart';

/// v1.0 Phase 2 (Motion): shared-axis tab transition.
///
/// Direction follows the tab index delta (a higher index enters from the
/// trailing edge, a lower one from the leading edge, mirrored in RTL), rapid
/// switches retarget the live springs instead of restarting or stacking them,
/// and reduced motion renders the child directly.
void main() {
  Widget wrap(
    Widget child, {
    bool reduced = false,
    TextDirection textDirection = TextDirection.ltr,
  }) {
    return ProviderScope(
      child: MediaQuery(
        data: MediaQueryData(
          size: const Size(400, 600),
          disableAnimations: reduced,
        ),
        child: Directionality(
          textDirection: textDirection,
          child: MotionScope(child: Center(child: child)),
        ),
      ),
    );
  }

  Widget switcher({
    required int index,
    SharedAxisAxis axis = SharedAxisAxis.x,
    Object? switchKey,
  }) {
    return SharedAxisSwitcher(
      switchKey: switchKey ?? index,
      index: index,
      axis: axis,
      child: const SizedBox(key: ValueKey('content'), width: 120, height: 80),
    );
  }

  Offset offsetOf(WidgetTester tester) {
    final transform = tester.widget<Transform>(
      find.descendant(
        of: find.byType(SharedAxisSwitcher),
        matching: find.byType(Transform),
      ),
    );
    final matrix = transform.transform;
    return Offset(matrix.storage[12], matrix.storage[13]);
  }

  Opacity opacityWidget(WidgetTester tester) => tester.widget<Opacity>(
    find.descendant(
      of: find.byType(SharedAxisSwitcher),
      matching: find.byType(Opacity),
    ),
  );

  testWidgets('rests fully visible at its final position', (tester) async {
    await tester.pumpWidget(wrap(switcher(index: 0)));

    expect(offsetOf(tester), Offset.zero);
    expect(opacityWidget(tester).opacity, 1);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a higher index enters from the trailing edge', (tester) async {
    await tester.pumpWidget(wrap(switcher(index: 0)));
    await tester.pumpWidget(wrap(switcher(index: 1)));

    expect(offsetOf(tester).dx, closeTo(16, 0.001));
    expect(opacityWidget(tester).opacity, closeTo(0, 0.001));
    expect(
      opacityWidget(tester).alwaysIncludeSemantics,
      isTrue,
      reason: 'a transition must not hide controls from screen readers',
    );

    await tester.pump(const Duration(milliseconds: 400));
    expect(offsetOf(tester).dx, lessThan(16));
    await tester.pump(const Duration(milliseconds: 600));
    expect(offsetOf(tester).dx, closeTo(0, 0.001));
    expect(opacityWidget(tester).opacity, closeTo(1, 0.001));
  });

  testWidgets('a lower index enters from the leading edge', (tester) async {
    await tester.pumpWidget(wrap(switcher(index: 2)));
    await tester.pumpWidget(wrap(switcher(index: 1)));

    expect(offsetOf(tester).dx, closeTo(-16, 0.001));

    await tester.pump(const Duration(milliseconds: 1000));
    expect(offsetOf(tester).dx, closeTo(0, 0.001));
  });

  testWidgets('mirrors the horizontal direction in RTL', (tester) async {
    await tester.pumpWidget(
      wrap(switcher(index: 0), textDirection: TextDirection.rtl),
    );
    await tester.pumpWidget(
      wrap(switcher(index: 1), textDirection: TextDirection.rtl),
    );
    expect(
      offsetOf(tester).dx,
      closeTo(-16, 0.001),
      reason: 'the trailing edge is on the left in RTL',
    );

    await tester.pump(const Duration(milliseconds: 1000));
    await tester.pumpWidget(
      wrap(switcher(index: 0), textDirection: TextDirection.rtl),
    );
    expect(
      offsetOf(tester).dx,
      closeTo(16, 0.001),
      reason: 'the leading edge is on the right in RTL',
    );
  });

  testWidgets('the vertical axis enters from below going forward, above '
      'going back', (tester) async {
    await tester.pumpWidget(wrap(switcher(index: 0, axis: SharedAxisAxis.y)));
    await tester.pumpWidget(wrap(switcher(index: 1, axis: SharedAxisAxis.y)));
    expect(offsetOf(tester).dy, closeTo(16, 0.001));
    expect(offsetOf(tester).dx, 0);

    await tester.pump(const Duration(milliseconds: 1000));
    await tester.pumpWidget(wrap(switcher(index: 0, axis: SharedAxisAxis.y)));
    expect(offsetOf(tester).dy, closeTo(-16, 0.001));
  });

  testWidgets('replays when the switch key changes', (tester) async {
    await tester.pumpWidget(wrap(switcher(index: 1, switchKey: 'a')));
    await tester.pumpWidget(wrap(switcher(index: 1, switchKey: 'b')));

    expect(offsetOf(tester).dx, closeTo(16, 0.001));
    expect(opacityWidget(tester).opacity, closeTo(0, 0.001));
  });

  testWidgets('rapid switches retarget the springs instead of restarting or '
      'stacking them', (tester) async {
    await tester.pumpWidget(wrap(switcher(index: 0)));
    await tester.pumpWidget(wrap(switcher(index: 1)));
    await tester.pump(const Duration(milliseconds: 60));

    final midFlight = offsetOf(tester).dx;
    expect(midFlight, lessThan(16), reason: 'the entrance must be in flight');
    expect(tester.hasRunningAnimations, isTrue);
    expect(tester.binding.transientCallbackCount, lessThanOrEqualTo(2));

    // Retarget while still in flight: a restart would jump back to the full
    // 16dp offset, a retarget keeps the current progress and velocity.
    await tester.pumpWidget(wrap(switcher(index: 2)));
    expect(offsetOf(tester).dx, lessThanOrEqualTo(midFlight));
    expect(tester.binding.transientCallbackCount, lessThanOrEqualTo(2));

    // And once more in the opposite direction.
    await tester.pumpWidget(wrap(switcher(index: 1)));
    expect(tester.binding.transientCallbackCount, lessThanOrEqualTo(2));

    await tester.pump(const Duration(milliseconds: 1000));
    expect(offsetOf(tester).dx, closeTo(0, 0.001));
    expect(opacityWidget(tester).opacity, closeTo(1, 0.001));
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion renders the child directly', (tester) async {
    await tester.pumpWidget(wrap(switcher(index: 0), reduced: true));
    await tester.pumpWidget(wrap(switcher(index: 1), reduced: true));

    expect(find.byKey(const ValueKey('content')), findsOneWidget);
    expect(find.byType(Opacity), findsNothing);
    expect(find.byType(Transform), findsNothing);
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.takeException(), isNull);
  });
}
