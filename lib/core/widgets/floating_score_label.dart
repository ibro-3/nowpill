import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:motor/motor.dart';

import '../motion/app_motion.dart';
import '../motion/motion_scheme_provider.dart';

/// A transient "+1" style label that floats up from a check-in and fades
/// away — micro-motion, not a hero moment.
///
/// The rise is geometry, so it rides a spatial spring (24dp of travel,
/// local decision, with the spring's bounded overshoot); the fade rides
/// the effects spring. When both settle the label calls [onDone] exactly
/// once so the caller can remove it from the tree. Decorative only: it is
/// excluded from semantics because the check state change itself is what
/// screen readers announce.
///
/// Under reduced motion there is no travelling label at all: the widget
/// renders nothing and calls [onDone] on the next frame.
class FloatingScoreLabel extends StatefulWidget {
  const FloatingScoreLabel({
    required this.text,
    required this.onDone,
    this.color,
    super.key,
  });

  /// Label text, e.g. `+1` (or `+8` for a measurable goal).
  final String text;

  /// Called once when the animation settles (or immediately, next frame,
  /// under reduced motion) so the caller can unmount this label.
  final VoidCallback onDone;

  /// Foreground color; defaults to the theme's primary role.
  final Color? color;

  @override
  State<FloatingScoreLabel> createState() => _FloatingScoreLabelState();
}

class _FloatingScoreLabelState extends State<FloatingScoreLabel>
    with TickerProviderStateMixin {
  /// How far the label rises. Local decision (not an M3 value): far enough
  /// to read as a float-up from a 32–48dp check control, short enough not
  /// to reach neighbouring rows.
  static const double _travel = 24;

  late final SingleMotionController _rise;
  late final SingleMotionController _fade;
  bool _doneCalled = false;
  bool _reducedDoneScheduled = false;

  @override
  void initState() {
    super.initState();
    _rise = SingleMotionController(
      motion: MotionTokens.expressive.spatialFast,
      vsync: this,
      initialValue: 0,
    );
    _fade = SingleMotionController(
      motion: MotionTokens.expressive.effectsFast,
      vsync: this,
      initialValue: 0,
    );
    _rise.animateTo(1);
    _fade.animateTo(1);
  }

  /// Calls [FloatingScoreLabel.onDone] exactly once. Completion is
  /// detected from settled controllers in the builder (the BubbleBurst
  /// pattern), not from the `animateTo` futures: retargeting the springs
  /// in `build` on a scheme switch cancels those futures, so awaiting
  /// them would never complete.
  void _finish() {
    if (!mounted || _doneCalled) return;
    _doneCalled = true;
    widget.onDone();
  }

  void _scheduleFinish() {
    if (_doneCalled) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
  }

  @override
  void dispose() {
    _rise.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final tokens = MotionScope.of(context);
    // Retarget both springs in flight on a scheme switch.
    _rise.motion = tokens.spatialFast;
    _fade.motion = tokens.effectsFast;

    if (tokens.reduced) {
      // Explicit reduced-motion branch: no travelling label. Remove
      // ourselves on the next frame so callers don't need to special-case.
      if (!_reducedDoneScheduled) {
        _reducedDoneScheduled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
      }
      return const SizedBox.shrink();
    }

    return ExcludeSemantics(
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: Listenable.merge([_rise, _fade]),
          builder: (context, _) {
            // The spatial rise overshoots past 1 mid-flight, so a settled
            // label is "both springs stopped", not a value threshold.
            if (!_rise.isAnimating && !_fade.isAnimating) {
              _scheduleFinish();
              return const SizedBox.shrink();
            }
            final riseTravel = _rise.value.clamp(0.0, 1.3);
            final riseClamped = _rise.value.clamp(0.0, 1.0);
            // Opacity rides the effects spring in and the clamped rise
            // out: appear fast, dissipate as the label finishes rising.
            final opacity = _fade.value.clamp(0.0, 1.0) * (1 - riseClamped);
            return Transform.translate(
              offset: Offset(0, -_travel * riseTravel),
              child: Opacity(
                opacity: opacity,
                child: Text(
                  widget.text,
                  style: theme.typography.emphasized.labelLarge.copyWith(
                    color: widget.color ?? theme.colorScheme.primary,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
