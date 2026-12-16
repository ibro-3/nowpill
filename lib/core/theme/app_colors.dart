import 'package:flutter/widgets.dart';

/// NowPill brand colors.
///
/// Mint is the primary seed; coral is the secondary accent; amber is the
/// tertiary. Together they drive the M3 tonal palettes (and, when enabled,
/// harmonize with Material You dynamic color).
///
/// These are seeds, not UI colors: widgets resolve the active role through
/// `AppIdentity.accentFor` (mint→primary, coral→secondary, amber→tertiary) so
/// the identity survives dark mode and dynamic color.
abstract final class AppColors {
  const AppColors._();

  /// Mint — primary brand seed.
  static const Color mint = Color(0xFF2DD4A8);

  /// Coral — secondary accent.
  static const Color coral = Color(0xFFFF6B5E);

  /// Warm amber — tertiary accent (streaks, highlights).
  static const Color amber = Color(0xFFFFB454);
}

/// Confetti palette shared by the celebration painters.
///
/// The first two follow the active scheme. The three fixed hues are a design
/// decision (not in M3): a celebration wants maximum saturation independent of
/// theme and contrast level, and the confetti is decorative, never text.
List<Color> celebrationColors(Color primary, Color tertiary) => [
  primary,
  tertiary,
  AppColors.amber,
  const Color(0xFF5B8DEF),
  const Color(0xFFEF5DA8),
];
