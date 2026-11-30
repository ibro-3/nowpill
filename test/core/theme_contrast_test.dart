import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Color;
import 'package:nowpill/core/theme/app_theme.dart';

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

  for (final brightness in ['light', 'dark']) {
    test('$brightness M3 role pairs meet 3:1 contrast', () {
      final scheme = brightness == 'light'
          ? AppTheme.light().colorScheme
          : AppTheme.dark().colorScheme;
      final pairs = <(String, Color, Color)>[
        ('onPrimary / primary', scheme.onPrimary, scheme.primary),
        ('onSecondary / secondary', scheme.onSecondary, scheme.secondary),
        ('onTertiary / tertiary', scheme.onTertiary, scheme.tertiary),
        ('onSurface / surface', scheme.onSurface, scheme.surface),
        ('onSurfaceVariant / surface', scheme.onSurfaceVariant, scheme.surface),
        (
          'onPrimaryContainer / primaryContainer',
          scheme.onPrimaryContainer,
          scheme.primaryContainer,
        ),
        (
          'onSecondaryContainer / secondaryContainer',
          scheme.onSecondaryContainer,
          scheme.secondaryContainer,
        ),
        (
          'onTertiaryContainer / tertiaryContainer',
          scheme.onTertiaryContainer,
          scheme.tertiaryContainer,
        ),
      ];
      for (final (name, fg, bg) in pairs) {
        expect(
          contrast(fg, bg),
          greaterThanOrEqualTo(3.0),
          reason: '$brightness $name is below M3\'s 3:1 role pair minimum',
        );
      }
    });
  }
}
