import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'ambient_clock.dart';
import 'app_motion.dart';
import 'motion_scheme_provider.dart';

/// Runs a continuous ambient animation on the shared [AmbientClock].
///
/// [builder] receives the elapsed seconds and returns the animated frame.
/// Reduced motion (or an inactive trigger) freezes the clock at zero, so
/// builders should map 0 to their neutral frame. An active loop keeps a ticker
/// running, so widget tests showing one must use explicit pumps rather than
/// `pumpAndSettle`.
class AmbientLoop extends StatefulWidget {
  const AmbientLoop({required this.active, required this.builder, super.key});

  /// Whether the loop should run. When false the clock is frozen at zero.
  final bool active;

  /// Builds the animated frame from the loop's elapsed seconds, where zero is
  /// the neutral frame shown whenever motion is reduced or inactive.
  final Widget Function(BuildContext context, double seconds) builder;

  @override
  State<AmbientLoop> createState() => _AmbientLoopState();
}

class _AmbientLoopState extends State<AmbientLoop>
    with SingleTickerProviderStateMixin {
  late final AmbientClock _clock = AmbientClock(this);

  /// The most recently built tokens and trigger state.
  ///
  /// The post-frame apply reads these fields instead of values captured when
  /// the callback was scheduled: a rebuild can land before the callback runs,
  /// and applying the stale capture would start (or keep) a ticker that
  /// reduced motion already stopped.
  MotionTokens? _latestTokens;
  bool _latestActive = false;

  MotionTokens? _appliedTokens;
  bool _appliedActive = false;
  bool _pending = false;

  void _apply() {
    if (!mounted) return;
    final tokens = _latestTokens;
    if (tokens == null) return;
    if (_latestActive && !tokens.reduced) {
      _clock.start();
    } else {
      _clock.reset();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = MotionScope.of(context);
    _latestTokens = tokens;
    _latestActive = widget.active;
    if ((tokens != _appliedTokens || widget.active != _appliedActive) &&
        !_pending) {
      _appliedTokens = tokens;
      _appliedActive = widget.active;
      _pending = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _pending = false;
        _apply();
      });
    }

    return AnimatedBuilder(
      animation: _clock.seconds,
      // Read the clock inside the builder so every tick redraws with a fresh
      // value; reduced motion pins it to the neutral frame.
      builder: (context, _) =>
          widget.builder(context, tokens.reduced ? 0.0 : _clock.seconds.value),
    );
  }
}

/// Slowly rotates [child] while [active], one continuous turn per [period].
///
/// Uses the shared [AmbientClock] rather than a spring: a settling animation
/// would stutter on every loop. Reduced motion (or an inactive trigger) freezes
/// the child at its static frame.
class SlowSpin extends StatelessWidget {
  const SlowSpin({
    required this.active,
    required this.child,
    this.period = const Duration(seconds: 12),
    super.key,
  });

  /// Whether the spin should run. When false the child is left unrotated.
  final bool active;

  final Widget child;

  /// Duration of one full rotation.
  final Duration period;

  @override
  Widget build(BuildContext context) {
    final periodSeconds =
        period.inMicroseconds / Duration.microsecondsPerSecond;
    return AmbientLoop(
      active: active,
      builder: (context, seconds) {
        final angle = periodSeconds > 0
            ? 2 * math.pi * seconds / periodSeconds
            : 0.0;
        return Transform.rotate(angle: angle, child: child);
      },
    );
  }
}

/// A gentle scale/opacity wave on [child] while [active], ~1.8s per cycle.
///
/// Same clock and reduced-motion behavior as [SlowSpin]: it freezes at the
/// neutral frame (scale 1, full opacity) instead of looping when motion is
/// reduced or inactive.
class FlamePulse extends StatelessWidget {
  const FlamePulse({required this.active, required this.child, super.key});

  /// Whether the pulse should run.
  final bool active;

  final Widget child;

  static const _periodSeconds = 1.8;

  @override
  Widget build(BuildContext context) {
    return AmbientLoop(
      active: active,
      builder: (context, seconds) {
        // Cosine-phased so the wave starts (and rests) at 0: the flame is
        // exactly neutral whenever the clock is frozen.
        final wave =
            0.5 - 0.5 * math.cos(2 * math.pi * seconds / _periodSeconds);
        return Transform.scale(
          scale: 1 + 0.1 * wave,
          child: Opacity(opacity: 1 - 0.15 * wave, child: child),
        );
      },
    );
  }
}
