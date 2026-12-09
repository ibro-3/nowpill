import 'package:flutter/widgets.dart';
import 'package:motor/motor.dart';

import 'app_motion.dart';
import 'motion_scheme_provider.dart';

/// The axis a [SharedAxisSwitcher] travels along.
enum SharedAxisAxis { x, y }

/// A token-driven shared-axis transition that replays whenever [switchKey]
/// changes.
///
/// The incoming content slides in from the edge the tab came from and fades
/// in: a higher [index] enters from the trailing edge (right in LTR, left in
/// RTL; below on the vertical axis), a lower one from the leading edge. The
/// slide is spatial (it overshoots on the expressive scheme); opacity is
/// carried by a separate effects spring so it never bounces. Reduced motion
/// renders the child directly.
///
/// The child is replaced in place by the caller (the shell keeps every branch
/// alive in an IndexedStack), so there is no outgoing subtree to animate
/// separately: the branch swap is instant and this widget animates the
/// incoming content over it.
class SharedAxisSwitcher extends StatefulWidget {
  const SharedAxisSwitcher({
    required this.switchKey,
    required this.index,
    required this.child,
    this.axis = SharedAxisAxis.x,
    super.key,
  });

  /// Changing this value replays the transition.
  final Object switchKey;

  /// The selected destination. Its delta against the previous index decides
  /// which edge the incoming content enters from.
  final int index;

  final Widget child;
  final SharedAxisAxis axis;

  @override
  State<SharedAxisSwitcher> createState() => _SharedAxisSwitcherState();
}

class _SharedAxisSwitcherState extends State<SharedAxisSwitcher>
    with TickerProviderStateMixin {
  /// Design decision (M3 publishes no distance): a short travel keeps the
  /// tab change legible without moving the whole branch.
  static const double _slideDistance = 16;

  late final SingleMotionController _spatial;
  late final SingleMotionController _effects;

  /// 1 when the new tab is later in the destination order (enter from the
  /// trailing edge), -1 when it is earlier (leading edge).
  int _direction = 1;

  @override
  void initState() {
    super.initState();
    _spatial = SingleMotionController(
      motion: MotionTokens.expressive.spatialFast,
      vsync: this,
      initialValue: 1,
    );
    _effects = SingleMotionController(
      motion: MotionTokens.expressive.effectsFast,
      vsync: this,
      initialValue: 1,
    );
  }

  @override
  void didUpdateWidget(SharedAxisSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.switchKey == widget.switchKey &&
        oldWidget.index == widget.index) {
      return;
    }
    if (widget.index != oldWidget.index) {
      _direction = widget.index > oldWidget.index ? 1 : -1;
    }
    // No tickers under reduced motion: the child renders directly.
    if (MotionScope.of(context).reduced) return;
    // A switch mid-flight retargets the live springs (motor keeps their
    // velocity) instead of restarting them: rapid tab taps read as one
    // continuous motion and never stack tickers.
    if (!_spatial.isAnimating && !_effects.isAnimating) {
      _spatial.value = 0;
      _effects.value = 0;
    }
    _spatial.animateTo(1);
    _effects.animateTo(1);
  }

  @override
  void dispose() {
    _spatial.dispose();
    _effects.dispose();
    super.dispose();
  }

  /// Translation for the incoming content at [progress] (0 = just arrived,
  /// 1 = in place).
  Offset _offsetFor(BuildContext context, double progress) {
    final remaining = _slideDistance * (1 - progress);
    switch (widget.axis) {
      case SharedAxisAxis.x:
        // Forward enters from the trailing edge. In RTL that edge is on the
        // left, so the horizontal sign mirrors with the text direction.
        final trailingIsRight =
            (Directionality.maybeOf(context) ?? TextDirection.ltr) ==
            TextDirection.ltr;
        final sign = _direction > 0
            ? (trailingIsRight ? 1.0 : -1.0)
            : (trailingIsRight ? -1.0 : 1.0);
        return Offset(sign * remaining, 0);
      case SharedAxisAxis.y:
        // Forward content sits below and rises into place; going back it
        // descends from above. Vertical layout is not mirrored in RTL.
        return Offset(0, _direction > 0 ? remaining : -remaining);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = MotionScope.of(context);
    _spatial.motion = tokens.spatialFast;
    _effects.motion = tokens.effectsFast;
    if (tokens.reduced) return widget.child;
    return AnimatedBuilder(
      animation: Listenable.merge([_spatial, _effects]),
      builder: (context, child) {
        final opacity = _effects.value.clamp(0.0, 1.0);
        return Opacity(
          // Keep semantics available from the first frame: a transition must
          // not hide controls from screen readers.
          alwaysIncludeSemantics: true,
          opacity: opacity,
          child: Transform.translate(
            offset: _offsetFor(context, _spatial.value),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}
