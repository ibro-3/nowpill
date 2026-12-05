import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:motor/motor.dart';

import 'app_motion.dart';
import 'motion_scheme_provider.dart';

/// A short bubble pop for micro-celebrations (a habit/task check-off):
/// a handful of circles burst outward from the center and fade.
///
/// Travel is geometry, so it rides a spatial spring (bounded overshoot:
/// bubbles fly slightly past their rest distance and settle back); opacity
/// rides the effects spring in and the clamped pop out, per M3's spring
/// roles (color/opacity never overshoot).
/// Plays once per [playToken] change and is absent under reduced motion,
/// so callers can leave it mounted unconditionally in a stack.
class BubbleBurst extends StatefulWidget {
  const BubbleBurst({required this.playToken, required this.colors, super.key});

  /// Increment to fire a new burst. 0 = never played.
  final int playToken;

  /// Palette cycled across the bubbles.
  final List<Color> colors;

  @override
  State<BubbleBurst> createState() => _BubbleBurstState();
}

class _BubbleBurstState extends State<BubbleBurst>
    with TickerProviderStateMixin {
  /// How far bubbles travel from the center. Design decision (not in M3):
  /// just past the 32dp pill they celebrate, without reaching neighbours.
  static const double _travel = 26;

  late final SingleMotionController _pop;
  late final SingleMotionController _fade;
  late List<_Bubble> _bubbles;
  int _lastToken = 0;

  @override
  void initState() {
    super.initState();
    _pop = SingleMotionController(
      motion: MotionTokens.expressive.spatialFast,
      vsync: this,
      initialValue: 0,
    );
    _fade = SingleMotionController(
      motion: MotionTokens.expressive.effectsFast,
      vsync: this,
      initialValue: 0,
    );
    _bubbles = _generate(widget.playToken);
    _lastToken = widget.playToken;
    if (widget.playToken > 0) {
      _pop.animateTo(1);
      _fade.animateTo(1);
    }
  }

  @override
  void didUpdateWidget(BubbleBurst oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playToken != _lastToken) {
      _lastToken = widget.playToken;
      _bubbles = _generate(widget.playToken);
      _pop
        ..value = 0
        ..animateTo(1);
      _fade
        ..value = 0
        ..animateTo(1);
    }
  }

  List<_Bubble> _generate(int seed) {
    final rng = math.Random(seed * 7919 + 13);
    return List.generate(8, (i) {
      final baseAngle = (i / 8) * 2 * math.pi;
      return _Bubble(
        angle: baseAngle + (rng.nextDouble() - 0.5) * 0.6,
        distance: _travel * (0.75 + rng.nextDouble() * 0.4),
        radius: 3 + rng.nextDouble() * 2.5,
      );
    });
  }

  @override
  void dispose() {
    _pop.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = MotionScope.of(context);
    // Retarget in flight on a scheme switch, like every other primitive.
    _pop.motion = tokens.spatialFast;
    _fade.motion = tokens.effectsFast;
    if (tokens.reduced || widget.playToken == 0 || widget.colors.isEmpty) {
      return const SizedBox.shrink();
    }
    return ExcludeSemantics(
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: Listenable.merge([_pop, _fade]),
          builder: (context, _) {
            // The spatial pop overshoots past 1 mid-flight, so completion is
            // "both springs settled", not a value threshold.
            if (!_pop.isAnimating && !_fade.isAnimating) {
              return const SizedBox.shrink();
            }
            final popTravel = _pop.value.clamp(0.0, 1.3);
            final popClamped = _pop.value.clamp(0.0, 1.0);
            // Opacity rides the effects spring in and the clamped pop out:
            // bubbles fade in fast, then dissipate as they finish travelling.
            // Radius (in the painter) depends on pop alone — multiplying it
            // by this combined fade would shrink bubbles to nothing early.
            final fade = _fade.value.clamp(0.0, 1.0) * (1 - popClamped);
            return CustomPaint(
              key: const ValueKey('bubble-burst-paint'),
              painter: _BubblePainter(
                bubbles: _bubbles,
                colors: widget.colors,
                pop: popTravel,
                fade: fade,
              ),
              size: Size.infinite,
            );
          },
        ),
      ),
    );
  }
}

class _Bubble {
  const _Bubble({
    required this.angle,
    required this.distance,
    required this.radius,
  });

  final double angle;
  final double distance;
  final double radius;
}

class _BubblePainter extends CustomPainter {
  _BubblePainter({
    required this.bubbles,
    required this.colors,
    required this.pop,
    required this.fade,
  });

  final List<_Bubble> bubbles;
  final List<Color> colors;
  final double pop;
  final double fade;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = Offset(size.width / 2, size.height / 2);
    for (var i = 0; i < bubbles.length; i++) {
      final bubble = bubbles[i];
      // Decelerating travel: most of the distance is covered early (the
      // bounded spatial overshoot carries bubbles slightly past, then back).
      // Radius shrinks with clamped pop only; alpha is the caller's fade.
      final clamped = pop.clamp(0.0, 1.0);
      final travel = bubble.distance * pop;
      final radius = bubble.radius * (1 - 0.55 * clamped);
      if (radius <= 0) continue;
      final paint = Paint()
        ..color = colors[i % colors.length].withValues(alpha: fade);
      canvas.drawCircle(
        center +
            Offset(
              math.cos(bubble.angle) * travel,
              math.sin(bubble.angle) * travel,
            ),
        radius,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_BubblePainter old) =>
      old.pop != pop || old.fade != fade || old.colors != colors;
}
