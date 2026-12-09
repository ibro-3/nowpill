import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import 'app_surfaces.dart';

/// The part of the day a habit belongs to, used by the Today timeline.
///
/// [anytime] is the fallback for habits with no reminder time.
enum DayPart { morning, afternoon, evening, anytime }

/// NowPill's identity primitives: the signature shape and the accent roles
/// that keep the brand recognizable across light, dark and dynamic color.
///
/// Accents always resolve through the M3 color scheme (mint→primary,
/// coral→secondary, amber→tertiary) rather than the raw seeds in `AppColors`,
/// so Material You harmonization and dark mode stay coherent.
abstract final class AppIdentity {
  const AppIdentity._();

  /// The signature NowPill silhouette: a capsule.
  ///
  /// Used for icon and label crops only — never as a backdrop for body text.
  static const M3EShapeKind iconShape = M3EShapeKind.pill;

  /// The accent role for [part] in [scheme], kept contrast-safe.
  ///
  /// The mapping follows the time of day: morning is the warm amber
  /// ([M3EColorScheme.tertiary]), afternoon the fresh mint
  /// ([M3EColorScheme.primary]) and evening the sunset coral
  /// ([M3EColorScheme.secondary]). [DayPart.anytime] has no time-of-day
  /// signal, so it keeps the primary brand role.
  ///
  /// Accents are non-text graphics (dots, chips, chart marks), which need 3:1
  /// against their container. Some light-scheme roles (secondary/tertiary) sit
  /// below that on `surface`, so the role is passed through
  /// [AppSurfaces.fill] against the surface: the hue survives, and the result
  /// is never a raw brand constant.
  static Color accentFor(DayPart part, M3EColorScheme scheme) {
    final role = switch (part) {
      DayPart.morning => scheme.tertiary,
      DayPart.afternoon => scheme.primary,
      DayPart.evening => scheme.secondary,
      DayPart.anytime => scheme.primary,
    };
    return AppSurfaces.fill(scheme, role, container: scheme.surface);
  }
}
