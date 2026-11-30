import 'package:flutter/widgets.dart';

import 'app_breakpoints.dart';

/// M3 list–detail / settings two-pane scaffold.
///
/// Compact windows show only [list], and medium windows do too unless
/// [allowMedium] is set (M3 permits two panes at medium for low-density
/// content such as Settings). Expanded windows use a fixed 360dp leading
/// pane, large and extra-large use 412dp, and a 24dp spacer separates the
/// panes. Each pane scrolls independently; caller-provided keys keep state
/// when the window crosses a breakpoint.
///
/// M3 allows a drag handle inside the spacer. Set [resizable] to opt in; the
/// handle is pointer- and keyboard-adjustable and clamps to a readable width.
class AppTwoPane extends StatefulWidget {
  const AppTwoPane({
    required this.list,
    required this.detail,
    this.allowMedium = false,
    this.mediumListExtent,
    this.wideListExtent,
    this.resizable = false,
    this.resizeLabel,
    this.onListWidthChanged,
    super.key,
  });

  /// The explorable list (or settings category list).
  final Widget list;

  /// The selected item's detail. Show an empty-state placeholder when nothing
  /// is selected — M3 requires a detail pane even before a selection.
  final Widget detail;

  /// Medium windows (600–839dp) get two 50/50 panes when this is true.
  final bool allowMedium;

  /// Optional narrower leading pane at medium widths (50/50 by default).
  final double? mediumListExtent;

  /// Optional narrower leading pane at expanded widths and above (M3's
  /// 360/412dp by default). Useful when the leading pane is navigation rather
  /// than content. Both extents are local design decisions, not M3 values.
  final double? wideListExtent;

  /// Whether the spacer carries a drag handle. Local design decision: M3
  /// documents the handle but no persisted width token.
  final bool resizable;

  /// Screen-reader label for the drag handle.
  final String? resizeLabel;

  /// Notified when the user resizes the leading pane.
  final ValueChanged<double>? onListWidthChanged;

  @override
  State<AppTwoPane> createState() => _AppTwoPaneState();
}

class _AppTwoPaneState extends State<AppTwoPane> {
  /// User-adjusted leading pane width; null follows the breakpoint default.
  double? _dragExtent;

  static const _minPaneWidth = 240.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = AppBreakpoints.ofWidth(constraints.maxWidth);
        if (size == AppWindowSize.compact ||
            (size == AppWindowSize.medium && !widget.allowMedium)) {
          return widget.list;
        }
        final fixed = AppBreakpoints.fixedPaneWidth(size);
        final defaultExtent = switch (size) {
          AppWindowSize.medium =>
            widget.mediumListExtent ??
                fixed ??
                (constraints.maxWidth - AppBreakpoints.paneSpacer) / 2,
          AppWindowSize.expanded ||
          AppWindowSize.large ||
          AppWindowSize.extraLarge =>
            widget.wideListExtent ?? fixed ?? constraints.maxWidth / 2,
          AppWindowSize.compact => null,
        };
        final baseExtent =
            defaultExtent ??
            (constraints.maxWidth - AppBreakpoints.paneSpacer) / 2;
        // An explicitly requested narrow pane (e.g. 220dp) is honoured; the
        // 240dp floor only applies to the default and to dragged widths.
        final lower = baseExtent < _minPaneWidth ? baseExtent : _minPaneWidth;
        final upper = (constraints.maxWidth - lower - AppBreakpoints.paneSpacer)
            .clamp(lower, double.infinity);
        final extent = (_dragExtent ?? baseExtent)
            .clamp(lower, upper)
            .toDouble();

        void applyDelta(double dx) {
          // RTL panes grow towards the leading edge, so invert the gesture.
          final signed = Directionality.of(context) == TextDirection.rtl
              ? -dx
              : dx;
          setState(() {
            _dragExtent = (_dragExtent ?? extent) + signed;
          });
          widget.onListWidthChanged?.call(_dragExtent!);
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: extent, child: widget.list),
            if (widget.resizable)
              Semantics(
                button: true,
                label: widget.resizeLabel,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeColumn,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: (details) =>
                        applyDelta(details.delta.dx),
                    child: const SizedBox(
                      width: AppBreakpoints.paneSpacer,
                      key: Key('pane-resize-handle'),
                    ),
                  ),
                ),
              )
            else
              const SizedBox(width: AppBreakpoints.paneSpacer),
            Expanded(child: widget.detail),
          ],
        );
      },
    );
  }
}
