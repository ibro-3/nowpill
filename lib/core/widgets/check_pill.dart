import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:motor/motor.dart';

import '../../l10n/generated/app_localizations.dart';
import '../motion/app_motion.dart';
import '../motion/bubble_burst.dart';
import '../motion/motion_scheme_provider.dart';
import '../motion/shape_morph.dart';
import '../motion/spring_press.dart';
import '../platform/haptics.dart';
import '../theme/app_surfaces.dart';

/// Identity for the one-shot turn played when the pill becomes checked.
final Track<double> _spinTrack = Track(
  const SingleMotionConverter(),
  initial: 0,
  debugLabel: 'check-pill-spin',
);

/// The signature NowPill check-off control.
///
/// At rest it is a capsule (pill) outline. When checked, a spatial spring
/// drives a shape morph into a cookie polygon while an effects spring carries
/// the fill, border and icon crossfade — so color never overshoots, but the
/// silhouette and its scale bounce. A press squish gives immediate feedback
/// before the data changes. Honors the active motion scheme (expressive bounce
/// vs. standard / reduced).
class CheckPill extends ConsumerStatefulWidget {
  const CheckPill({
    required this.checked,
    required this.onChanged,
    this.size = 32,
    this.hitSize = 48,
    this.activeColor,
    this.semanticLabel,
    super.key,
  });

  final bool checked;
  final ValueChanged<bool> onChanged;

  /// Painted diameter. Stays small so rows remain dense.
  final double size;

  /// Minimum gesture diameter. M3 requires a 48x48dp target regardless of
  /// how small the visual is.
  final double hitSize;

  final Color? activeColor;
  final String? semanticLabel;

  @override
  ConsumerState<CheckPill> createState() => _CheckPillState();
}

class _CheckPillState extends ConsumerState<CheckPill>
    with TickerProviderStateMixin {
  late final SingleMotionController _shape;
  late final SingleMotionController _fill;
  late final TrackController _spin;
  late final Morph _morph;

  /// Incremented on each check-off to fire a [BubbleBurst] (0 = never).
  int _burstToken = 0;

  @override
  void initState() {
    super.initState();
    _morph = shapeMorph(M3EShapeKind.pill, M3EShapeKind.cookie9Sided);
    _shape = SingleMotionController(
      motion: MotionTokens.expressive.spatialFast,
      vsync: this,
      initialValue: widget.checked ? 1 : 0,
    );
    _fill = SingleMotionController(
      motion: MotionTokens.expressive.effectsFast,
      vsync: this,
      initialValue: widget.checked ? 1 : 0,
    );
    // A one-shot turn when the control becomes checked. Ending on a full turn
    // leaves the box visually upright without a snap at the end. Velocity
    // tracking is off: the turn is programmatic, so a jump to 0 must not seed
    // the next spin with momentum from the previous one.
    _spin = TrackController(
      vsync: this,
      velocityTracking: const VelocityTracking.off(),
    );
  }

  @override
  void didUpdateWidget(CheckPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.checked != widget.checked) {
      final target = widget.checked ? 1.0 : 0.0;
      _shape.animateTo(target);
      _fill.animateTo(target);
      final tokens = MotionScope.of(context);
      if (widget.checked && !tokens.reduced) {
        _burstToken++;
        _spin
          ..set([_spinTrack.value(0)])
          ..animate([
            _spinTrack([
              TrackStep.to(0.0, motion: tokens.spatialDefault),
              TrackStep.to(1.0, motion: tokens.spatialDefault),
            ]),
          ]);
      }
    }
  }

  @override
  void dispose() {
    _shape.dispose();
    _fill.dispose();
    _spin.dispose();
    super.dispose();
  }

  /// The pill is the app's check-in control everywhere it appears, so the cue
  /// lives here instead of at each call site. A check-in is a light
  /// confirmation; undoing one is a lighter selection tick.
  void _handleTap() {
    final haptics = ref.read(hapticsProvider);
    if (widget.checked) {
      haptics.selection();
    } else {
      haptics.light();
    }
    widget.onChanged(!widget.checked);
  }

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final tokens = MotionScope.of(context);
    final active = widget.activeColor ?? theme.colorScheme.primary;
    final outline = theme.colorScheme.outline;

    // Retarget both springs in flight on a scheme switch.
    _shape.motion = tokens.spatialFast;
    _fill.motion = tokens.effectsFast;

    // container: true keeps the pill a distinct semantics node even inside
    // cards that merge sibling text into their spoken label — screen readers
    // (and tests) can target the check control on its own.
    return Semantics(
      container: true,
      button: true,
      checked: widget.checked,
      label:
          widget.semanticLabel ??
          (widget.checked
              ? AppLocalizations.of(context).completedLabel
              : AppLocalizations.of(context).markComplete),
      child: SpringPress(
        child: GestureDetector(
          onTap: _handleTap,
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            width: widget.hitSize,
            height: widget.hitSize,
            child: Center(
              child: SizedBox(
                width: widget.size,
                height: widget.size,
                child: AnimatedBuilder(
                  animation: Listenable.merge([_shape, _fill, _spin]),
                  builder: (context, _) {
                    final shapeT = _shape.value.clamp(0.0, 1.0);
                    final fillT = _fill.value.clamp(0.0, 1.0);
                    final spinT = _spin.value(_spinTrack);
                    // Spring overshoot is expressed as scale, never as progress
                    // past the end of the polygon morph (which would extrapolate
                    // its geometry).
                    final overshoot = (_shape.value - 1).clamp(0.0, 0.35);
                    final fill = Color.lerp(
                      theme.colorScheme.surfaceContainerHigh,
                      active,
                      fillT,
                    )!;
                    // A user-chosen habit color is not `primary`, so `onPrimary`
                    // gives no contrast guarantee (white on mint/amber is ~1.8:1).
                    // Pick the paired role from the accent's luminance instead.
                    final iconColor = Color.lerp(
                      outline,
                      AppSurfaces.onAccent(theme.colorScheme, active),
                      fillT,
                    )!;
                    final border = Color.lerp(outline, active, fillT)!;
                    return Transform.rotate(
                      key: const Key('check-pill-spin'),
                      angle: spinT * 2 * math.pi,
                      child: Transform.scale(
                        scale: 1 + 0.12 * overshoot,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            CustomPaint(
                              painter: MorphShapePainter(
                                morph: _morph,
                                progress: shapeT,
                                fill: fill,
                                borderColor: border,
                                // My design decision (not in M3): a slightly bolder
                                // outline keeps the unchecked pill readable at 32dp.
                                borderWidth: 2.0,
                              ),
                              child: Center(
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    IgnorePointer(
                                      // Opacity is an effect: crossfade on the fill
                                      // spring, not on the overshooting shape spring.
                                      child: Opacity(
                                        opacity: 1 - fillT,
                                        child: Transform.rotate(
                                          angle: shapeT * 0.4,
                                          child: Icon(
                                            M3EIcons.circle_outlined,
                                            size: widget.size * 0.55,
                                            color: iconColor,
                                          ),
                                        ),
                                      ),
                                    ),
                                    IgnorePointer(
                                      child: Opacity(
                                        opacity: fillT,
                                        child: Transform.rotate(
                                          angle: (1 - shapeT) * -0.4,
                                          child: Icon(
                                            M3EIcons.check,
                                            size: widget.size * 0.55,
                                            color: iconColor,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Positioned.fill(
                              child: BubbleBurst(
                                playToken: _burstToken,
                                colors: [
                                  active,
                                  theme.colorScheme.secondary,
                                  theme.colorScheme.tertiary,
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
