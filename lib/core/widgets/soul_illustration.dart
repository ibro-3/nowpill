import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import '../motion/ambient_clock.dart';
import '../motion/app_motion.dart';
import '../motion/motion_scheme_provider.dart';

/// One illustration language for empty states: a central [shape] circled by
/// smaller satellite shapes, every fill an M3 color role.
///
/// Decoration only: it is excluded from semantics and ignores pointers. The
/// orbit runs on the ambient clock and freezes completely (no ticker) under
/// reduced motion. My design decision (not in M3): M3 has no empty-state
/// illustration component, so this composition is NowPill's own; the
/// proportions keep every satellite inside the square footprint at any
/// [size].
class SoulIllustration extends ConsumerWidget {
  const SoulIllustration({required this.shape, required this.size, super.key});

  /// Silhouette of the central shape; each empty state picks the kind that
  /// matches its feature.
  final M3EShapeKind shape;

  /// Side of the square footprint, in logical pixels.
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IgnorePointer(
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: size,
          child: _SoulOrbit(shape: shape, size: size),
        ),
      ),
    );
  }
}

/// A satellite track: (shape, orbit x, orbit y, size, phase, speed, pulse).
///
/// Every length is a fraction of the footprint so the composition scales as
/// one unit. Orbits are slightly elliptical and each satellite pulses at its
/// own rate, which keeps the group from reading as a rigid spinning ring.
typedef _Satellite = (
  M3EShapeKind,
  double,
  double,
  double,
  double,
  double,
  double,
);

/// The animated part of [SoulIllustration].
///
/// Split out because an [AmbientClock] needs a [TickerProvider], while the
/// public widget stays a [ConsumerWidget] so screens can compose it inside
/// Riverpod scopes.
class _SoulOrbit extends StatefulWidget {
  const _SoulOrbit({required this.shape, required this.size});

  final M3EShapeKind shape;
  final double size;

  @override
  State<_SoulOrbit> createState() => _SoulOrbitState();
}

class _SoulOrbitState extends State<_SoulOrbit>
    with SingleTickerProviderStateMixin {
  static const _satellites = <_Satellite>[
    (M3EShapeKind.circle, 0.34, 0.30, 0.16, 0.0, 1.0, 1.3),
    (M3EShapeKind.pill, 0.32, 0.34, 0.20, 1.9, 1.27, 0.8),
    (M3EShapeKind.softBurst, 0.36, 0.27, 0.14, 3.4, 0.79, 1.6),
    (M3EShapeKind.cookie6Sided, 0.30, 0.35, 0.12, 5.0, 1.43, 1.1),
  ];

  late final AmbientClock _clock = AmbientClock(
    this,
    debugLabel: 'SoulIllustration.orbit',
  );

  MotionTokens? _applied;
  bool _pending = false;

  /// Ambient motion is time-based rather than spring-based: a settling spring
  /// would make an orbit look stiff, and a monotonic clock never jumps.
  void _apply(MotionTokens tokens) {
    if (!mounted) return;
    if (tokens.reduced) {
      _clock.reset();
    } else {
      _clock.start();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final tokens = MotionScope.of(context);
    if (tokens != _applied && !_pending) {
      _applied = tokens;
      _pending = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _pending = false;
        _apply(tokens);
      });
    }

    final scheme = theme.colorScheme;
    final colors = <Color>[
      scheme.secondaryContainer,
      scheme.tertiaryContainer,
      scheme.surfaceContainerHigh,
      scheme.primaryContainer,
    ];
    final period = tokens.ambientOrbit.inMicroseconds / 1000000.0;
    final spinPeriod = tokens.ambientSpin.inMicroseconds / 1000000.0;
    final center = widget.size * 0.46;

    return AnimatedBuilder(
      animation: _clock.seconds,
      builder: (context, _) {
        // Read the clock here, not in build: the value must be fresh on every
        // tick or the orbit redraws with a stale angle.
        final seconds = tokens.reduced ? 0.0 : _clock.seconds.value;
        final turn = spinPeriod > 0 ? 2 * math.pi * seconds / spinPeriod : 0.0;
        return Stack(
          alignment: Alignment.center,
          children: [
            for (var i = 0; i < _satellites.length; i++)
              _satellite(colors, i, seconds, period),
            Transform.rotate(
              key: const Key('soul-illustration-center'),
              angle: turn,
              child: M3EShapeContainer(
                kind: widget.shape,
                width: center,
                height: center,
                color: scheme.primaryContainer,
                child: Center(
                  child: M3EShapeContainer.circle(
                    width: center * 0.34,
                    height: center * 0.34,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _satellite(List<Color> colors, int i, double seconds, double period) {
    final (kind, rx, ry, fraction, phase, speed, pulse) = _satellites[i];
    final a = period > 0
        ? 2 * math.pi * (seconds / period) * speed + phase
        : 0.0;
    final scale = 1 + 0.12 * math.sin(a * pulse);
    final side = fraction * widget.size;
    return Transform.translate(
      offset: Offset(
        rx * widget.size * math.cos(a),
        ry * widget.size * math.sin(a),
      ),
      child: Transform.rotate(
        angle: a * 0.25,
        child: Transform.scale(
          scale: scale,
          child: M3EShapeContainer(
            kind: kind,
            width: side,
            height: side,
            color: colors[i % colors.length],
          ),
        ),
      ),
    );
  }
}
