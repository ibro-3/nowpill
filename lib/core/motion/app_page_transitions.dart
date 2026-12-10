import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart'
    show
        FadeForwardsPageTransitionsBuilder,
        PageTransitionsTheme,
        TargetPlatform,
        ThemeData;
import 'package:motor/motor.dart';

import 'app_motion.dart';
import 'motion_scheme_provider.dart';

/// NowPill's page transitions for the Material (M3E) theme.
///
/// Android gets [NowPillPageTransitionsBuilder]: a spring-settled fade +
/// scale built from [MotionTokens], so a pushed page arrives with the same
/// expressive physics as the rest of the app. Every other platform keeps its
/// Material default (Cupertino on iOS/macOS, zoom on desktop), and tab roots
/// keep their `NoTransitionPage`.
///
/// ## Predictive back
///
/// Flutter 3.50 gives a [PageTransitionsBuilder] no public hook for the back
/// gesture: the detector that forwards `PredictiveBackEvent` progress to the
/// route is private to material, and only the framework's own
/// `PredictiveBackPageTransitionsBuilder` mounts it. This theme therefore ships
/// the spring-settled fallback only: pushes, pops and the Android back button
/// all settle on the spring, while the predictive-back gesture preview is not
/// available to it. The gesture check stays a manual, device-gated item in the
/// roadmap.
abstract final class NowPillPageTransitions {
  const NowPillPageTransitions._();

  /// Platform builders with Android replaced by the app's spring builder.
  ///
  /// The map is seeded from [PageTransitionsTheme]'s own defaults so every
  /// other platform keeps exactly the transition Material (and therefore M3E)
  /// ships today.
  static final PageTransitionsTheme theme = PageTransitionsTheme(
    builders: {
      ...const PageTransitionsTheme().builders,
      TargetPlatform.android: const NowPillPageTransitionsBuilder(),
    },
  );

  /// Projects [theme] onto [data] without touching any other theme field.
  ///
  /// Used both by the `MaterialApp` theme and by the immediate `Theme` the
  /// expressive host provides inside the router (the one routes actually
  /// resolve).
  static ThemeData apply(ThemeData data) =>
      data.copyWith(pageTransitionsTheme: theme);
}

/// The Android page transition: a spring-settled fade + scale.
///
/// Spatial movement (scale) uses the active scheme's spatial spring; opacity
/// uses its effects spring so it never overshoots. Reduced motion falls back
/// to the framework's fade-forwards transition, matching the rest of the app's
/// motion fallbacks.
class NowPillPageTransitionsBuilder extends PageTransitionsBuilder {
  /// Creates the app's Android page transition builder.
  const NowPillPageTransitionsBuilder();

  // M3's long duration token for a full-screen route transition. The visible
  // motion is spring-shaped; this only bounds the route's bookkeeping.
  @override
  Duration get transitionDuration => M3EMotion.long1;

  @override
  Duration get reverseTransitionDuration => M3EMotion.long1;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final tokens = MotionScope.of(context);
    if (tokens.reduced) {
      return const FadeForwardsPageTransitionsBuilder(
        allowSnapshotting: false,
      ).buildTransitions(route, context, animation, secondaryAnimation, child);
    }
    return SpringPageTransition(
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      tokens: tokens,
      child: child,
    );
  }
}

/// The spring-settled page transition widget.
///
/// Incoming routes scale up from 94% and fade in on the spatial/effects
/// springs. A route being covered fades out and scales down slightly on its
/// [secondaryAnimation], so the two pages move as one coordinated transition.
/// The springs are evaluated as [Curve]s over the route's own animation, so the
/// transition always ends exactly on its rest state.
///
/// The reverse leg (pop) plays each spring from its rising edge
/// ([Curve.flipped]) instead of replaying its settled tail backwards: a spring
/// is already within a percent of rest a third of the way through its
/// simulation, so the un-flipped curve would keep the popping page fully
/// visible for most of the reverse duration and then whip it away.
class SpringPageTransition extends StatefulWidget {
  /// Creates a spring page transition.
  const SpringPageTransition({
    required this.animation,
    required this.secondaryAnimation,
    required this.tokens,
    required this.child,
    super.key,
  });

  /// The route's entrance/exit animation (0 hidden, 1 settled).
  final Animation<double> animation;

  /// The animation of the route below this one being covered.
  final Animation<double> secondaryAnimation;

  /// The resolved motion tokens for the active scheme.
  final MotionTokens tokens;

  /// The page content.
  final Widget child;

  @override
  State<SpringPageTransition> createState() => _SpringPageTransitionState();
}

class _SpringPageTransitionState extends State<SpringPageTransition> {
  // The incoming page starts slightly smaller than its final size: enough to
  // read as a spring settle, not enough to reflow the page underneath.
  static const double _entranceScale = 0.94;

  // The covered page recedes a touch while the next one lands.
  static const double _coveredScale = 0.96;

  late CurvedAnimation _scale;
  late CurvedAnimation _opacity;
  late CurvedAnimation _coveredScaleAnimation;
  late CurvedAnimation _coveredOpacity;

  @override
  void initState() {
    super.initState();
    _createCurves();
  }

  @override
  void didUpdateWidget(SpringPageTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation ||
        oldWidget.secondaryAnimation != widget.secondaryAnimation ||
        oldWidget.tokens != widget.tokens) {
      _disposeCurves();
      _createCurves();
    }
  }

  @override
  void dispose() {
    _disposeCurves();
    super.dispose();
  }

  void _createCurves() {
    // Forward: the spring's own trajectory. Reverse: the same spring entered
    // from its expressive rising edge, so the pop moves immediately.
    final spatial = _SpringCurve(widget.tokens.spatialDefault);
    final effects = _SpringCurve(widget.tokens.effectsDefault);
    final coveredSpatial = _SpringCurve(widget.tokens.spatialFast);
    final coveredEffects = _SpringCurve(widget.tokens.effectsFast);

    _scale = CurvedAnimation(
      parent: widget.animation,
      curve: spatial,
      reverseCurve: spatial.flipped,
    );
    _opacity = CurvedAnimation(
      parent: widget.animation,
      curve: effects,
      reverseCurve: effects.flipped,
    );
    _coveredScaleAnimation = CurvedAnimation(
      parent: widget.secondaryAnimation,
      curve: coveredSpatial,
      reverseCurve: coveredSpatial.flipped,
    );
    _coveredOpacity = CurvedAnimation(
      parent: widget.secondaryAnimation,
      curve: coveredEffects,
      reverseCurve: coveredEffects.flipped,
    );
  }

  void _disposeCurves() {
    _scale.dispose();
    _opacity.dispose();
    _coveredScaleAnimation.dispose();
    _coveredOpacity.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = _scale.drive(Tween<double>(begin: _entranceScale, end: 1));
    final opacity = _opacity.drive(Tween<double>(begin: 0, end: 1));
    final coveredScale = _coveredScaleAnimation.drive(
      Tween<double>(begin: 1, end: _coveredScale),
    );
    final coveredOpacity = _coveredOpacity.drive(
      Tween<double>(begin: 1, end: 0),
    );

    return AnimatedBuilder(
      animation: Listenable.merge([
        widget.animation,
        widget.secondaryAnimation,
      ]),
      child: widget.child,
      builder: (context, child) {
        // Effects springs are critically damped, but a raw simulation can still
        // round past its bounds; Opacity asserts on values outside 0…1.
        final fade =
            opacity.value.clamp(0.0, 1.0) *
            coveredOpacity.value.clamp(0.0, 1.0);
        return Opacity(
          opacity: fade,
          child: Transform.scale(
            scale: scale.value * coveredScale.value,
            child: child,
          ),
        );
      },
    );
  }
}

/// A [Motion]'s spring shape as a [Curve], normalized to end exactly at 1.
///
/// A spring simulation is asymptotic: at `t == 1` it is usually within a
/// fraction of a percent of its target, but not exactly on it. Leaving that
/// residual in would park every settled transition a hair off its rest state,
/// so the curve is divided by its own endpoint value.
class _SpringCurve extends Curve {
  _SpringCurve(Motion motion) : _motionCurve = MotionCurve(motion: motion);

  final MotionCurve _motionCurve;
  late final double _end = _motionCurve.transform(1);

  @override
  double transformInternal(double t) =>
      _end == 0 ? 1 : _motionCurve.transform(t) / _end;
}
