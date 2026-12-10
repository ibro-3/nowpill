import 'package:flutter/widgets.dart';
import 'package:motor/motor.dart';

import '../motion/app_motion.dart';
import '../motion/motion_scheme_provider.dart';

/// Builds the drawn-on frame for a 0→1 [progress].
///
/// [child] is the widget passed to [SpringDrawOn.child], handed through
/// unchanged so a static subtree is not rebuilt on every spring tick.
typedef SpringDrawOnBuilder = Widget Function(
  BuildContext context,
  double progress,
  Widget child,
);

/// Drives a one-shot 0→1 spatial spring and exposes it to [progressBuilder].
///
/// The progress is the shape of a chart drawing itself on: callers clamp it
/// into their geometry (a bar's height, a line's path length) so nothing is
/// ever drawn beyond its final extent. The value handed to the builder is
/// already clamped to 0…1: the expressive spring overshoots, and a draw-on
/// has no meaningful overshoot (the path cannot be longer than itself).
///
/// Under reduced motion the builder receives 1.0 on the first frame and no
/// ticker runs. When new data arrives mid-flight the live spring retargets
/// (motor keeps the current value and velocity) instead of restarting from 0,
/// so rapid changes read as one continuous draw.
class SpringDrawOn extends StatefulWidget {
  const SpringDrawOn({
    required this.child,
    required this.progressBuilder,
    super.key,
  });

  /// The widget being drawn on, passed through to [progressBuilder].
  final Widget child;

  /// Builds the drawn-on frame for the current progress.
  final SpringDrawOnBuilder progressBuilder;

  @override
  State<SpringDrawOn> createState() => _SpringDrawOnState();
}

class _SpringDrawOnState extends State<SpringDrawOn>
    with SingleTickerProviderStateMixin {
  late final SingleMotionController _progress;

  /// Whether the draw has been started (or is unnecessary under reduced
  /// motion), so a later scheme flip never replays a finished draw.
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _progress = SingleMotionController(
      motion: MotionTokens.expressive.spatialDefault,
      vsync: this,
      initialValue: 0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tokens = MotionScope.of(context);
    _progress.motion = tokens.spatialDefault;
    if (tokens.reduced) {
      // Reduced motion: report 1.0 immediately and never run a ticker.
      _progress.value = 1;
      _started = true;
      return;
    }
    if (!_started) {
      _started = true;
      _progress.animateTo(1);
    }
  }

  @override
  void didUpdateWidget(SpringDrawOn oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.child == widget.child) return;
    // New data mid-flight retargets the live spring (value and velocity are
    // kept); a settled draw (including the reduced-motion 1.0) stays settled
    // instead of replaying.
    if (_progress.isAnimating || _progress.value < 1) {
      _progress.animateTo(1);
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = MotionScope.of(context);
    // Retarget in flight if the scheme changes mid-animation.
    _progress.motion = tokens.spatialDefault;
    if (tokens.reduced) {
      return widget.progressBuilder(context, 1.0, widget.child);
    }
    return AnimatedBuilder(
      animation: _progress,
      builder: (context, child) => widget.progressBuilder(
        context,
        _progress.value.clamp(0.0, 1.0),
        child!,
      ),
      child: widget.child,
    );
  }
}
