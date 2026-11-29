import 'package:flutter/widgets.dart';

import 'app_breakpoints.dart';

/// Centres window-wide content and caps its width so text and cards stay
/// readable on desktop instead of stretching across a 1440–2560dp window.
///
/// M3 publishes margins and pane widths but no maximum width for a content
/// feed, so [maxWidth] is a local design decision: 960dp suits the card lists
/// used by Today, Tasks, Habits and Search. Chat and editor forms override it
/// with 640dp to match their existing columns.
class AppContentPane extends StatelessWidget {
  const AppContentPane({required this.child, this.maxWidth = 960, super.key});

  final Widget child;

  /// Maximum width of the centred content.
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth;
        if (available.isFinite && available <= maxWidth) return child;
        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: child,
          ),
        );
      },
    );
  }
}

/// Adds the M3 window-class leading/trailing margin around a pane.
///
/// Only use this on content that does not already supply its own 16dp padding;
/// doubling the margin would push content too far from the window edge.
class AppPaneMargin extends StatelessWidget {
  const AppPaneMargin({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final margin = AppBreakpoints.margin(constraints.maxWidth);
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: margin),
          child: child,
        );
      },
    );
  }
}
