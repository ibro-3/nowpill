import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/motion/motion_scheme_provider.dart';
import 'package:nowpill/core/theme/app_theme.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/features/chat/chat_providers.dart';
import 'package:nowpill/features/chat/chat_screen.dart';

import '../helpers/test_localizations.dart';

/// M3E token regressions for the chat surface: exact type steps, role contrast
/// and 48dp targets in the bubble action sheet.
void main() {
  double luminance(Color color) {
    double channel(double c) => c <= 0.04045
        ? c / 12.92
        : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * channel(color.r) +
        0.7152 * channel(color.g) +
        0.0722 * channel(color.b);
  }

  double contrast(Color a, Color b) {
    final la = luminance(a);
    final lb = luminance(b);
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  test('chat uses the exact M3 baseline type steps', () {
    final theme = M3EThemeData.light();
    expect(theme.typography.baseline.bodyMedium.fontSize, 14);
    expect(theme.typography.baseline.bodyMedium.height, 20 / 14);
    expect(theme.typography.baseline.labelSmall.fontSize, 11);
    expect(theme.typography.baseline.labelSmall.height, 16 / 11);
    expect(theme.typography.baseline.labelMedium.fontSize, 12);
    expect(theme.typography.baseline.titleLarge.fontSize, 22);
  });

  test('small text roles clear 4.5:1 on the filled card surface', () {
    final colors = M3EThemeData.light().colorScheme;
    expect(
      contrast(colors.onSurface, colors.surfaceContainerHighest),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      contrast(colors.onSurfaceVariant, colors.surfaceContainerHighest),
      greaterThanOrEqualTo(4.5),
    );
  });

  test('link primary clears 4.5:1 on the filled card in both themes', () {
    for (final colors in [
      AppTheme.light().colorScheme,
      AppTheme.dark().colorScheme,
    ]) {
      expect(
        contrast(colors.primary, colors.surfaceContainerHighest),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  testWidgets('bubble actions live in a long-press sheet with 48dp targets', (
    tester,
  ) async {
    final now = DateTime(2026, 11, 25, 9);
    final note = ChatNote(
      id: 1,
      uuid: 'n1',
      createdAt: now,
      updatedAt: now,
      body: 'hello',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          chatHistoryNotesProvider.overrideWith((ref) => Stream.value([note])),
          // The mic only exists on mobile; offer it here so the 48dp target
          // can be measured without faking a target platform.
          voiceMemoAvailableProvider.overrideWithValue(true),
        ],
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: MediaQuery(
            data: const MediaQueryData(size: Size(400, 800)),
            child: M3ETheme(
              data: M3EThemeData.light(),
              child: const MotionScope(child: ChatScreen()),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final mic = find.byKey(const ValueKey('chat-mic'));
    expect(mic, findsOneWidget);
    expect(
      tester.getSize(mic).height,
      greaterThanOrEqualTo(48),
      reason: 'the mic keeps a 48dp touch target',
    );

    await tester.longPress(find.text('hello'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    for (final key in ['chat-action-reply', 'chat-action-delete']) {
      final target = find.byKey(ValueKey(key));
      expect(target, findsOneWidget, reason: '$key is in the action sheet');
      expect(
        tester.getSize(target).height,
        greaterThanOrEqualTo(48),
        reason: '$key keeps a 48dp touch target',
      );
    }
  });
}
