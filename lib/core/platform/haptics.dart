import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../settings/app_settings.dart';
import '../settings/app_settings_provider.dart';

/// The app's semantic haptic vocabulary.
///
/// Call sites ask for a *meaning* (a selection moved, a check-in landed, the
/// day is done, a hero moment arrived) instead of a platform primitive, so the
/// choreography stays consistent and can be recorded in tests.
abstract interface class Haptics {
  /// A choice moved: navigation, undo, a skipped day.
  void selection();

  /// A check-in landed.
  void light();

  /// A bigger beat: the all-done celebration or a destructive confirm.
  void medium();

  /// The heaviest beat, reserved for hero moments (the milestone ceremony).
  void heavy();
}

/// Sends the cues to the platform through [HapticFeedback].
///
/// [HapticFeedback] is already a no-op where the platform has no haptics (web,
/// desktop without a vibrator, the test environment), so there is nothing to
/// feature-detect here.
class SystemHaptics implements Haptics {
  const SystemHaptics();

  @override
  void selection() => unawaited(HapticFeedback.selectionClick());

  @override
  void light() => unawaited(HapticFeedback.lightImpact());

  @override
  void medium() => unawaited(HapticFeedback.mediumImpact());

  @override
  void heavy() => unawaited(HapticFeedback.heavyImpact());
}

/// The platform haptics, before the user's preference is applied.
///
/// This is the seam tests replace with a recording fake; [hapticsProvider]
/// layers the setting on top so call sites cannot bypass it.
final systemHapticsProvider = Provider<Haptics>((ref) {
  return const SystemHaptics();
});

/// Haptics that stay silent because the user turned them off.
class _SilentHaptics implements Haptics {
  const _SilentHaptics();

  @override
  void selection() {}

  @override
  void light() {}

  @override
  void medium() {}

  @override
  void heavy() {}
}

/// Haptics honoring [AppSettings.hapticsEnabled].
///
/// Deliberately independent of [AppSettings.motionMode]: reducing motion is a
/// visual accessibility choice, while haptics are a separate sense and keep
/// working (or stay off) on their own setting.
final hapticsProvider = Provider<Haptics>((ref) {
  final enabled = ref.watch(
    currentSettingsProvider.select((s) => s.hapticsEnabled),
  );
  final system = ref.watch(systemHapticsProvider);
  return enabled ? system : const _SilentHaptics();
});
