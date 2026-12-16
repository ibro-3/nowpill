import 'package:flutter/widgets.dart';

/// Paints a rise + fade spring pair: opacity follows [fade], the vertical
/// offset follows [rise]. Shared by the entrance and switcher widgets.
class SpringFadeSlide extends StatelessWidget {
  const SpringFadeSlide({
    required this.rise,
    required this.fade,
    required this.riseDistance,
    required this.child,
    super.key,
  });

  final Animation<double> rise;
  final Animation<double> fade;
  final double riseDistance;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([rise, fade]),
      builder: (context, child) {
        final riseValue = rise.value.clamp(0.0, 1.0);
        final fadeValue = fade.value.clamp(0.0, 1.0);
        return Opacity(
          // Keep semantics available from the first frame: an entrance must
          // not hide controls from screen readers (or from widget tests).
          alwaysIncludeSemantics: true,
          opacity: fadeValue,
          child: Transform.translate(
            offset: Offset(0, riseDistance * (1 - riseValue)),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}
