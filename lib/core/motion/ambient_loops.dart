import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'ambient_clock.dart';
import 'app_motion.dart';
import 'motion_scheme_provider.dart';

/// Slowly rotates [child] while [active], one continuous turn per [period].
///
/// Uses the shared [AmbientClock] rather than a spring: a settling animation
/// would stutter on every loop. Reduced motion (or an inactive trigger) freezes
/// the child at its static frame. An active loop keeps a ticker running, so
/// widget tests showing one must use explicit pumps rather than `pumpAndSettle`.
class SlowSpin extends StatefulWidget {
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
  State<SlowSpin> createState() => _SlowSpinState();
}

class _SlowSpinState extends State<SlowSpin>
    with SingleTickerProviderStateMixin {
  late final AmbientClock _clock = AmbientClock(this);
  MotionTokens? _applied;
  bool _appliedActive = false;
  bool _pending = false;

  void _apply(MotionTokens tokens) {
    if (!mounted) return;
    if (widget.active && !tokens.reduced) {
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
    if ((tokens != _applied || widget.active != _appliedActive) && !_pending) {
      _applied = tokens;
      _appliedActive = widget.active;
      _pending = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _pending = false;
        _apply(tokens);
      });
    }

    final periodSeconds =
        widget.period.inMicroseconds / Duration.microsecondsPerSecond;
    return AnimatedBuilder(
      animation: _clock.seconds,
      builder: (context, child) {
        // Read the clock inside the builder so every tick redraws with a fresh
        // angle; reduced motion pins it to the static frame.
        final seconds = tokens.reduced ? 0.0 : _clock.seconds.value;
        final angle = periodSeconds > 0
            ? 2 * math.pi * seconds / periodSeconds
            : 0.0;
        return Transform.rotate(angle: angle, child: child);
      },
      child: widget.child,
    );
  }
}

/// A gentle scale/opacity wave on [child] while [active], ~1.8s per cycle.
///
/// Same clock and reduced-motion behavior as [SlowSpin]: it freezes at the
/// neutral frame (scale 1, full opacity) instead of looping when motion is
/// reduced or inactive. An active loop keeps a ticker running, so widget tests
/// showing one must use explicit pumps rather than `pumpAndSettle`.
class FlamePulse extends StatefulWidget {
  const FlamePulse({required this.active, required this.child, super.key});

  /// Whether the pulse should run.
  final bool active;

  final Widget child;

  @override
  State<FlamePulse> createState() => _FlamePulseState();
}

class _FlamePulseState extends State<FlamePulse>
    with SingleTickerProviderStateMixin {
  static const _periodSeconds = 1.8;

  late final AmbientClock _clock = AmbientClock(this);
  MotionTokens? _applied;
  bool _appliedActive = false;
  bool _pending = false;

  void _apply(MotionTokens tokens) {
    if (!mounted) return;
    if (widget.active && !tokens.reduced) {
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
    if ((tokens != _applied || widget.active != _appliedActive) && !_pending) {
      _applied = tokens;
      _appliedActive = widget.active;
      _pending = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _pending = false;
        _apply(tokens);
      });
    }

    return AnimatedBuilder(
      animation: _clock.seconds,
      builder: (context, child) {
        final seconds = tokens.reduced ? 0.0 : _clock.seconds.value;
        // Cosine-phased so the wave starts (and rests) at 0: the flame is
        // exactly neutral whenever the clock is frozen.
        final wave =
            0.5 - 0.5 * math.cos(2 * math.pi * seconds / _periodSeconds);
        return Transform.scale(
          scale: 1 + 0.1 * wave,
          child: Opacity(opacity: 1 - 0.15 * wave, child: child),
        );
      },
      child: widget.child,
    );
  }
}
