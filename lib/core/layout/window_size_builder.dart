import 'package:flutter/widgets.dart';

import 'app_breakpoints.dart';

/// Builds from the *parent's* allocated width and the resolved M3 window
/// size, rather than from `MediaQuery.sizeOf(context)`.
///
/// Screens live inside `AppContentPane` and, at wider breakpoints, panes;
/// the app window can be much wider than the space a screen actually gets.
/// Deriving layout decisions from the window would therefore pick the wrong
/// breakpoint as soon as a screen is placed in a pane.
typedef AppWindowSizeWidgetBuilder = Widget Function(
  BuildContext context,
  BoxConstraints constraints,
  AppWindowSize size,
);

/// Convenience [LayoutBuilder] that resolves [AppBreakpoints.ofWidth] once.
class AppWindowBuilder extends StatelessWidget {
  const AppWindowBuilder({required this.builder, super.key});

  final AppWindowSizeWidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => builder(
        context,
        constraints,
        AppBreakpoints.ofWidth(constraints.maxWidth),
      ),
    );
  }
}
