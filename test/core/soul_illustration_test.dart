import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:nowpill/core/motion/motion_scheme_provider.dart';
import 'package:nowpill/core/theme/app_colors.dart';
import 'package:nowpill/core/widgets/soul_illustration.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The shared empty-state illustration: a decorative, scalable composition
/// that paints only M3 role colors and freezes completely under reduced
/// motion.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Widget wrap(Widget child, {required bool reduced}) {
    return ProviderScope(
      child: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: M3ETheme(
            data: M3EThemeData.light(),
            child: MotionScope(child: Center(child: child)),
          ),
        ),
      ),
    );
  }

  /// Pumps the illustration and lets the post-frame ambient clock start settle.
  Future<void> pumpIllustration(
    WidgetTester tester, {
    bool reduced = false,
  }) async {
    await tester.pumpWidget(
      wrap(
        const SoulIllustration(shape: M3EShapeKind.cookie9Sided, size: 96),
        reduced: reduced,
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  /// Tears the tree down so the ambient ticker is disposed before the test
  /// binding checks for leaked tickers.
  Future<void> disposeIllustration(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  List<List<double>> transformStorage(WidgetTester tester) => tester
      .widgetList<Transform>(
        find.descendant(
          of: find.byType(SoulIllustration),
          matching: find.byType(Transform),
        ),
      )
      .map((transform) => List<double>.of(transform.transform.storage))
      .toList();

  testWidgets('renders a decorative 96dp composition', (tester) async {
    await pumpIllustration(tester);

    expect(tester.getSize(find.byType(SoulIllustration)), const Size(96, 96));
    expect(
      find.descendant(
        of: find.byType(SoulIllustration),
        matching: find.byType(M3EShapeContainer),
      ),
      findsAtLeastNWidgets(5),
    );
    expect(
      find.descendant(
        of: find.byType(SoulIllustration),
        matching: find.byType(IgnorePointer),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(SoulIllustration),
        matching: find.byType(ExcludeSemantics),
      ),
      findsOneWidget,
    );

    await disposeIllustration(tester);
  });

  testWidgets('paints only M3 role colors, never raw brand seeds', (
    tester,
  ) async {
    await pumpIllustration(tester);

    final scheme = M3EThemeData.light().colorScheme;
    final roles = <Color>{
      scheme.primary,
      scheme.onPrimary,
      scheme.primaryContainer,
      scheme.onPrimaryContainer,
      scheme.secondary,
      scheme.onSecondary,
      scheme.secondaryContainer,
      scheme.onSecondaryContainer,
      scheme.tertiary,
      scheme.onTertiary,
      scheme.tertiaryContainer,
      scheme.onTertiaryContainer,
      scheme.error,
      scheme.onError,
      scheme.errorContainer,
      scheme.onErrorContainer,
      scheme.surface,
      scheme.onSurface,
      scheme.onSurfaceVariant,
      scheme.surfaceContainerLowest,
      scheme.surfaceContainerLow,
      scheme.surfaceContainer,
      scheme.surfaceContainerHigh,
      scheme.surfaceContainerHighest,
      scheme.surfaceDim,
      scheme.surfaceBright,
      scheme.inverseSurface,
      scheme.onInverseSurface,
      scheme.inversePrimary,
      scheme.outline,
      scheme.outlineVariant,
      scheme.shadow,
      scheme.scrim,
      scheme.surfaceTint,
      scheme.emphasis,
      scheme.onEmphasis,
      scheme.info,
      scheme.success,
      scheme.warning,
      scheme.danger,
      scheme.surfaceStrong,
      scheme.onSurfaceStrong,
      scheme.outlineStrong,
    };
    final fills = tester
        .widgetList<M3EShapeContainer>(
          find.descendant(
            of: find.byType(SoulIllustration),
            matching: find.byType(M3EShapeContainer),
          ),
        )
        .map((shape) => shape.color)
        .toList();

    expect(fills, isNotEmpty);
    for (final fill in fills) {
      expect(roles, contains(fill), reason: '$fill is not an M3 role color');
    }
    final brandSeeds = {AppColors.mint, AppColors.coral, AppColors.amber};
    expect(
      brandSeeds.intersection(fills.toSet()),
      isEmpty,
      reason: 'raw brand seeds leaked into the illustration',
    );

    await disposeIllustration(tester);
  });

  testWidgets('is static under reduced motion: no ticker, no movement', (
    tester,
  ) async {
    await pumpIllustration(tester, reduced: true);
    await tester.pump(const Duration(milliseconds: 200));

    expect(
      tester.hasRunningAnimations,
      isFalse,
      reason: 'reduced motion must not run the ambient ticker',
    );
    final before = transformStorage(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(transformStorage(tester), before);

    await disposeIllustration(tester);
  });

  testWidgets('orbits under expressive motion', (tester) async {
    await pumpIllustration(tester);

    expect(tester.hasRunningAnimations, isTrue);
    final before = transformStorage(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(transformStorage(tester), isNot(before));

    await disposeIllustration(tester);
  });
}
