import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart'
    show FadeForwardsPageTransitionsBuilder;
import 'package:motor/motor.dart';

import 'app_motion.dart';
import 'motion_scheme_provider.dart';
import 'shape_morph.dart';

/// The card-badge geometry captured at tap time, in global coordinates.
///
/// The optional [color] and [icon] let the flight overlay start as a faithful
/// copy of the badge (the habit card fills them in) without this core file
/// depending on any feature widget.
@immutable
class ContainerTransformSource {
  const ContainerTransformSource({
    required this.rect,
    this.shape = M3EShapeKind.cookie6Sided,
    this.color,
    this.icon,
  });

  final Rect rect;
  final M3EShapeKind shape;
  final Color? color;
  final IconData? icon;
}

/// A one-shot mailbox from the tapped card to the pushed detail route.
///
/// The card [register]s its badge rect before invoking its `onTap`; the
/// router's page builder [take]s it once when constructing the
/// [ContainerTransformRoute]. Entries are consumed on read, so a later deep
/// link can never reuse a stale rect from an earlier tap.
abstract final class ContainerTransformSources {
  const ContainerTransformSources._();

  /// Cap on unconsumed entries (taps that did not navigate, e.g. multi-select),
  /// so the mailbox cannot grow without bound over a session.
  static const int _maxPending = 8;

  static final Map<Object, ContainerTransformSource> _pending = {};

  static void register(Object id, ContainerTransformSource source) {
    if (_pending.length >= _maxPending && !_pending.containsKey(id)) {
      _pending.remove(_pending.keys.first);
    }
    _pending[id] = source;
  }

  static ContainerTransformSource? take(Object id) => _pending.remove(id);

  @visibleForTesting
  static void clear() => _pending.clear();
}

/// Splits a spatial spring value into flight geometry and overshoot.
///
/// The morph path must never be fed progress above 1: extrapolating polygon
/// geometry past the target distorts the shape. The residual overshoot is
/// expressed as a small scale instead, per the motion audit rule.
@immutable
class ContainerTransformFlightProgress {
  const ContainerTransformFlightProgress(this.spring);

  /// Raw, unbounded spring value (0 at the source, 1 at the destination).
  final double spring;

  /// Clamped 0…1 progress for rect lerp and shape morph.
  double get geometry => spring.clamp(0.0, 1.0);

  /// Slight settle bump for the overshoot part of the spring (1 at rest).
  double get scale {
    final overshoot = spring - 1.0;
    if (overshoot <= 0) return 1.0;
    return 1.0 + (overshoot * 0.5).clamp(0.0, 0.06);
  }
}

/// A page route that flies the tapped card badge into the detail header.
///
/// The flight is a positioned overlay: it morphs [sourceRect] into the rect
/// reported by the [ContainerTransform] wrapping the destination header with
/// the spatial spring, while the page body fades in on the effects spring.
///
/// Falls back to the standard fade-forwards transition when:
/// * reduced motion is requested ([MotionScope]),
/// * there is no [sourceRect] (deep link straight to the detail),
/// * or the source rect no longer intersects the screen (card scrolled away).
class ContainerTransformRoute<T> extends PageRoute<T> {
  ContainerTransformRoute({
    required this.builder,
    this.sourceRect,
    this.sourceShape,
    this.sourceColor,
    this.sourceIcon,
    super.settings,
  });

  final WidgetBuilder builder;

  /// Badge rect at tap time, in global coordinates.
  final Rect? sourceRect;

  /// Badge silhouette at tap time; the header is always a 6-sided cookie.
  final M3EShapeKind? sourceShape;

  /// Badge fill/icon, so the overlay starts as a copy of the card badge.
  final Color? sourceColor;
  final IconData? sourceIcon;

  @override
  bool get opaque => true;

  @override
  bool get maintainState => true;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 500);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 400);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return builder(context);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final tokens = MotionScope.of(context);
    final source = _visibleSource(context);
    if (tokens.reduced || source == null) {
      return const FadeForwardsPageTransitionsBuilder(
        allowSnapshotting: false,
      ).buildTransitions(this, context, animation, secondaryAnimation, child);
    }
    return _ContainerTransformTransition(
      animation: animation,
      sourceRect: source,
      sourceShape: sourceShape ?? M3EShapeKind.cookie6Sided,
      sourceColor: sourceColor,
      sourceIcon: sourceIcon,
      tokens: tokens,
      child: child,
    );
  }

  /// The source rect clipped to the screen, or null when it is empty or fully
  /// off-screen (a scrolled-away card must not fly from nowhere).
  Rect? _visibleSource(BuildContext context) {
    final rect = sourceRect;
    if (rect == null || rect.isEmpty) return null;
    final screen = Offset.zero & MediaQuery.sizeOf(context);
    if (!screen.overlaps(rect)) return null;
    return rect.intersect(screen);
  }
}

/// Adapts a [ContainerTransformRoute] to the [Page]-based API go_router's
/// `pageBuilder` expects (a [Page] describes a route; it is not one).
class ContainerTransformPage<T> extends Page<T> {
  const ContainerTransformPage({
    required this.builder,
    this.sourceRect,
    this.sourceShape,
    this.sourceColor,
    this.sourceIcon,
    super.key,
    super.name,
    super.arguments,
  });

  final WidgetBuilder builder;
  final Rect? sourceRect;
  final M3EShapeKind? sourceShape;
  final Color? sourceColor;
  final IconData? sourceIcon;

  @override
  Route<T> createRoute(BuildContext context) {
    return ContainerTransformRoute<T>(
      settings: this,
      builder: builder,
      sourceRect: sourceRect,
      sourceShape: sourceShape,
      sourceColor: sourceColor,
      sourceIcon: sourceIcon,
    );
  }
}

/// Marks the destination header of a [ContainerTransformRoute] flight.
///
/// Wraps the widget the badge should land on (the detail header shape). It
/// measures itself after layout and reports its global rect to the flight.
/// Without an enclosing flight (embedded two-pane detail, deep link fallback)
/// it is a no-op and simply renders [child].
class ContainerTransform extends StatefulWidget {
  const ContainerTransform({required this.child, super.key});

  final Widget child;

  /// Key of the flight overlay, so tests can assert it appears and settles.
  static const Key flightKey = ValueKey('container-transform-flight');

  @override
  State<ContainerTransform> createState() => _ContainerTransformState();
}

class _ContainerTransformState extends State<ContainerTransform> {
  _ContainerTransformFlightController? _controller;
  bool _measureScheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller = _ContainerTransformScope.maybeOf(context)?.controller;
    _scheduleMeasure();
  }

  @override
  Widget build(BuildContext context) {
    // Re-measure after layout changes (provider rebuilds, resize).
    _scheduleMeasure();
    return widget.child;
  }

  void _scheduleMeasure() {
    final controller = _controller;
    if (controller == null || _measureScheduled) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) return;
      controller.destination = box.localToGlobal(Offset.zero) & box.size;
    });
  }
}

/// Drives the container-transform flight: badge rect → header rect.
class _ContainerTransformTransition extends StatefulWidget {
  const _ContainerTransformTransition({
    required this.animation,
    required this.sourceRect,
    required this.sourceShape,
    required this.tokens,
    required this.child,
    this.sourceColor,
    this.sourceIcon,
  });

  final Animation<double> animation;
  final Rect sourceRect;
  final M3EShapeKind sourceShape;
  final Color? sourceColor;
  final IconData? sourceIcon;
  final MotionTokens tokens;
  final Widget child;

  @override
  State<_ContainerTransformTransition> createState() =>
      _ContainerTransformTransitionState();
}

class _ContainerTransformTransitionState
    extends State<_ContainerTransformTransition>
    with TickerProviderStateMixin {
  late final SingleMotionController _flight;
  late final SingleMotionController _fade;
  final _ContainerTransformFlightController _destination =
      _ContainerTransformFlightController();
  Rect? _destinationRect;

  @override
  void initState() {
    super.initState();
    _flight = SingleMotionController(
      motion: widget.tokens.spatialDefault,
      vsync: this,
      initialValue: 0,
    );
    _fade = SingleMotionController(
      motion: widget.tokens.effectsDefault,
      vsync: this,
      initialValue: 0,
    );
    _destination.addListener(_handleDestination);
    widget.animation.addStatusListener(_handleRouteStatus);
    // The route's animation proxy can report a stale completed/1.0 status on
    // its very first build, so never branch on it here: always launch the
    // springs and let [_handleRouteStatus] retarget them on a pop.
    _flight.animateTo(1);
    _fade.animateTo(1);
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_handleRouteStatus);
    _destination
      ..removeListener(_handleDestination)
      ..dispose();
    _flight.dispose();
    _fade.dispose();
    super.dispose();
  }

  void _handleRouteStatus(AnimationStatus status) {
    switch (status) {
      case AnimationStatus.reverse:
        _flight.animateTo(0);
        _fade.animateTo(0);
      case AnimationStatus.dismissed:
        _flight.value = 0;
        _fade.value = 0;
      case AnimationStatus.forward:
      case AnimationStatus.completed:
        break;
    }
  }

  void _handleDestination() {
    final rect = _destination.destination;
    if (rect == _destinationRect) return;
    setState(() => _destinationRect = rect);
  }

  @override
  Widget build(BuildContext context) {
    // Retarget in flight if the scheme changes; motor keeps value/velocity.
    _flight.motion = widget.tokens.spatialDefault;
    _fade.motion = widget.tokens.effectsDefault;

    return AnimatedBuilder(
      animation: Listenable.merge([_flight, _fade]),
      builder: (context, _) {
        final progress = ContainerTransformFlightProgress(_flight.value);
        final fade = _fade.value.clamp(0.0, 1.0);
        final destination = _destinationRect;
        final rect = destination == null
            ? widget.sourceRect
            : Rect.lerp(widget.sourceRect, destination, progress.geometry)!;
        final inFlight = _flight.status != AnimationStatus.completed;

        return Stack(
          fit: StackFit.expand,
          children: [
            Opacity(
              // Keep semantics from the first frame: a transition must not
              // hide controls from screen readers.
              alwaysIncludeSemantics: true,
              opacity: fade,
              child: _ContainerTransformScope(
                controller: _destination,
                child: widget.child,
              ),
            ),
            if (inFlight)
              Positioned.fromRect(
                rect: rect,
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    child: Transform.scale(
                      scale: progress.scale,
                      child: _FlightBadge(
                        key: ContainerTransform.flightKey,
                        progress: progress.geometry,
                        shape: widget.sourceShape,
                        color: widget.sourceColor,
                        icon: widget.sourceIcon,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// The flying badge: the card silhouette morphing into the header shape.
class _FlightBadge extends StatelessWidget {
  const _FlightBadge({
    required this.progress,
    required this.shape,
    super.key,
    this.color,
    this.icon,
  });

  final double progress;
  final M3EShapeKind shape;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final fill = (color ?? theme.colorScheme.primary).withValues(alpha: 0.18);
    return CustomPaint(
      painter: MorphShapePainter(
        morph: shapeMorph(shape, M3EShapeKind.cookie6Sided),
        progress: progress,
        fill: fill,
      ),
      child: Center(
        child: icon == null
            ? null
            : Icon(
                icon,
                size: 22 + 6 * progress,
                color: theme.colorScheme.onSurfaceVariant,
              ),
      ),
    );
  }
}

/// Publishes the destination rect from the header up to the flight overlay.
class _ContainerTransformScope extends InheritedWidget {
  const _ContainerTransformScope({
    required this.controller,
    required super.child,
  });

  final _ContainerTransformFlightController controller;

  static _ContainerTransformScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ContainerTransformScope>();

  @override
  bool updateShouldNotify(_ContainerTransformScope oldWidget) =>
      controller != oldWidget.controller;
}

class _ContainerTransformFlightController extends ChangeNotifier {
  Rect? _destination;

  Rect? get destination => _destination;

  set destination(Rect? value) {
    if (_destination == value) return;
    _destination = value;
    notifyListeners();
  }
}
