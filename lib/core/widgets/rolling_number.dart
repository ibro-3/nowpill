import 'package:flutter/widgets.dart';
import 'package:motor/motor.dart';

import '../motion/app_motion.dart';
import '../motion/motion_scheme_provider.dart';

/// Default display format: the plain decimal number.
String _defaultFormat(int value) => '$value';

/// A rolling "odometer" number.
///
/// When [value] changes, the outgoing numeral slides away while the incoming
/// one slides in, crossfading between them. The slide is a geometry change, so
/// it runs on the spatial spring; the crossfade is an effect, so it runs on the
/// effects spring (which never overshoots past fully opaque).
///
/// Screen readers always hear [semanticsLabel] (or the formatted final value),
/// never a mid-roll frame. Under reduced motion the value snaps into place.
class RollingNumber extends StatelessWidget {
  const RollingNumber({
    required this.value,
    required this.style,
    this.formatter = _defaultFormat,
    this.semanticsLabel,
    super.key,
  });

  /// The number to display.
  final int value;

  /// Style of the numeral.
  final TextStyle style;

  /// Turns [value] into the displayed string (and the default semantics
  /// label).
  final String Function(int value) formatter;

  /// Accessibility label. Defaults to the formatted value.
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final text = formatter(value);
    return _RollingDigits(
      value: value,
      text: text,
      style: style,
      semanticsLabel: semanticsLabel ?? text,
    );
  }
}

class _RollingDigits extends StatefulWidget {
  const _RollingDigits({
    required this.value,
    required this.text,
    required this.style,
    required this.semanticsLabel,
  });

  final int value;
  final String text;
  final TextStyle style;
  final String semanticsLabel;

  @override
  State<_RollingDigits> createState() => _RollingDigitsState();
}

class _RollingDigitsState extends State<_RollingDigits>
    with TickerProviderStateMixin {
  late final SingleMotionController _slide;
  late final SingleMotionController _fade;
  late String _previousText;
  late String _currentText;
  bool _forward = true;

  @override
  void initState() {
    super.initState();
    _previousText = widget.text;
    _currentText = widget.text;
    _slide = SingleMotionController(
      motion: MotionTokens.expressive.spatialDefault,
      vsync: this,
      initialValue: 1,
    );
    // The digit position slides (spatial); the crossfade is an effect so it
    // can never overshoot past fully opaque.
    _fade = SingleMotionController(
      motion: MotionTokens.expressive.effectsDefault,
      vsync: this,
      initialValue: 1,
    );
  }

  @override
  void didUpdateWidget(_RollingDigits oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text == widget.text && oldWidget.value == widget.value) {
      return;
    }
    _previousText = oldWidget.text;
    _currentText = widget.text;
    _forward = widget.value >= oldWidget.value;
    if (MotionScope.of(context).reduced) {
      // Reduced motion: no roll, just the final value.
      _slide.value = 1;
      _fade.value = 1;
    } else {
      _slide
        ..value = 0
        ..animateTo(1);
      _fade
        ..value = 0
        ..animateTo(1);
    }
  }

  @override
  void dispose() {
    _slide.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = MotionScope.of(context);
    // Retarget in flight if the motion scheme changes mid-roll.
    _slide.motion = tokens.spatialDefault;
    _fade.motion = tokens.effectsDefault;
    // Tabular figures: a numeral that changes in place must not shift width.
    final style = widget.style.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Semantics(
      label: widget.semanticsLabel,
      child: ExcludeSemantics(
        child: tokens.reduced
            ? Text(widget.text, style: style)
            : ClipRect(
                child: AnimatedBuilder(
                  animation: Listenable.merge([_slide, _fade]),
                  builder: (context, _) {
                    final t = _slide.value.clamp(0.0, 1.0);
                    final f = _fade.value.clamp(0.0, 1.0);
                    // Outgoing numeral slides away, incoming slides in.
                    final dir = _forward ? 1.0 : -1.0;
                    return Stack(
                      clipBehavior: Clip.hardEdge,
                      children: [
                        // Invisible sizer keeps the box stable while rolling.
                        Opacity(
                          opacity: 0,
                          child: Text(_currentText, style: style),
                        ),
                        Positioned.fill(
                          child: FractionalTranslation(
                            key: const Key('rolling-number-outgoing'),
                            translation: Offset(0, -dir * t),
                            child: Opacity(
                              opacity: 1 - f,
                              child: Align(
                                alignment: Alignment.center,
                                child: Text(_previousText, style: style),
                              ),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: FractionalTranslation(
                            key: const Key('rolling-number-incoming'),
                            translation: Offset(0, dir * (1 - t)),
                            child: Opacity(
                              opacity: f,
                              child: Align(
                                alignment: Alignment.center,
                                child: Text(_currentText, style: style),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
      ),
    );
  }
}
