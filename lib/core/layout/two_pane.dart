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
class AppTwoPane extends StatelessWidget {
  const AppTwoPane({
    required this.list,
    required this.detail,
    this.allowMedium = false,
    this.mediumListExtent,
    this.wideListExtent,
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

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = AppBreakpoints.ofWidth(constraints.maxWidth);
        if (size == AppWindowSize.compact ||
            (size == AppWindowSize.medium && !allowMedium)) {
          return list;
        }
        final fixed = AppBreakpoints.fixedPaneWidth(size);
        final extent = switch (size) {
          AppWindowSize.medium => mediumListExtent ?? fixed,
          AppWindowSize.expanded ||
          AppWindowSize.large ||
          AppWindowSize.extraLarge => wideListExtent ?? fixed,
          AppWindowSize.compact => null,
        };
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (extent == null)
              Expanded(child: list)
            else
              SizedBox(width: extent, child: list),
            const SizedBox(width: AppBreakpoints.paneSpacer),
            Expanded(child: detail),
          ],
        );
      },
    );
  }
}
