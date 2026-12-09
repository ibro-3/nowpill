import 'package:flutter/widgets.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:nowpill/core/theme/app_identity.dart';
import 'package:nowpill/core/theme/app_surfaces.dart';
import 'package:nowpill/core/theme/app_theme.dart';

/// The identity layer resolves accents from M3 roles, never from the raw brand
/// seeds, so light/dark and dynamic color stay harmonious.
void main() {
  test('DayPart covers the day in display order', () {
    expect(DayPart.values, const [
      DayPart.morning,
      DayPart.afternoon,
      DayPart.evening,
      DayPart.anytime,
    ]);
  });

  test('iconShape is the signature pill family', () {
    expect(AppIdentity.iconShape, M3EShapeKind.pill);
  });

  final schemes = <(String, M3EColorScheme)>[
    ('light', AppTheme.light().colorScheme),
    ('dark', AppTheme.dark().colorScheme),
  ];

  for (final (brightness, scheme) in schemes) {
    test(
      'accentFor resolves day parts through their M3 role in $brightness',
      () {
        final expected = <DayPart, Color>{
          DayPart.morning: scheme.tertiary,
          DayPart.afternoon: scheme.primary,
          DayPart.evening: scheme.secondary,
          DayPart.anytime: scheme.primary,
        };
        for (final MapEntry(key: part, value: role) in expected.entries) {
          expect(
            AppIdentity.accentFor(part, scheme),
            AppSurfaces.fill(scheme, role, container: scheme.surface),
            reason: '$part must start from its scheme role',
          );
        }
      },
    );

    test('every accent clears 3:1 against surface in $brightness', () {
      for (final part in DayPart.values) {
        expect(
          AppSurfaces.contrast(
            AppIdentity.accentFor(part, scheme),
            scheme.surface,
          ),
          greaterThanOrEqualTo(3),
          reason: '$part accent must stay visible on surface',
        );
      }
    });
  }
}
