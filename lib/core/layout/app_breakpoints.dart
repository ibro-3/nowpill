/// Shared Material 3 window-class breakpoints and spacing values.
///
/// The numbers here are published M3 values (see the layout reference):
/// compact < 600dp, medium 600–839dp, expanded 840–1199dp, large 1200–1599dp
/// and extra-large >= 1600dp; margins are 16dp compact and 24dp otherwise,
/// panes are separated by a 24dp spacer, and fixed panes default to 360dp at
/// expanded and 412dp at large/extra-large.
///
/// Layout decisions must be made from the width of the *app window* (or, even
/// better, the parent's BoxConstraints) — never from the physical device or
/// its orientation. Resizable windows and multi-window modes make those poor
/// predictors of available space.
abstract final class AppBreakpoints {
  const AppBreakpoints._();

  /// M3 compact/expanded boundary (also where the shell swaps bar for rail).
  static const double compactMax = 600;

  /// M3 expanded breakpoint (where two panes become the recommendation).
  static const double mediumMax = 840;

  /// M3 large breakpoint.
  static const double largeMin = 1200;

  /// M3 extra-large breakpoint.
  static const double extraLargeMin = 1600;

  /// Leading/trailing margin on compact windows.
  static const double compactMargin = 16;

  /// Leading/trailing margin on medium and wider windows.
  static const double regularMargin = 24;

  /// Space between two panes.
  static const double paneSpacer = 24;

  /// Default fixed-pane width at the expanded breakpoint.
  static const double expandedPaneWidth = 360;

  /// Default fixed-pane width at large and extra-large breakpoints.
  static const double largePaneWidth = 412;

  /// Resolves a window class from an available width in dp.
  static AppWindowSize ofWidth(double width) {
    if (width < compactMax) return AppWindowSize.compact;
    if (width < mediumMax) return AppWindowSize.medium;
    if (width < largeMin) return AppWindowSize.expanded;
    if (width < extraLargeMin) return AppWindowSize.large;
    return AppWindowSize.extraLarge;
  }

  /// M3 layout margin for a window of [width].
  static double margin(double width) =>
      width < compactMax ? compactMargin : regularMargin;

  /// Default fixed-pane width for a window class. Compact/medium windows use
  /// single panes (or 50/50 at medium), so they have no fixed pane.
  static double? fixedPaneWidth(AppWindowSize size) => switch (size) {
    AppWindowSize.expanded => expandedPaneWidth,
    AppWindowSize.large || AppWindowSize.extraLarge => largePaneWidth,
    AppWindowSize.compact || AppWindowSize.medium => null,
  };
}

/// Material 3 window classes, named after their width breakpoints.
enum AppWindowSize {
  compact,
  medium,
  expanded,
  large,
  extraLarge;

  /// Whether M3 recommends multi-column/two-pane content at this width.
  bool get isWide => index >= AppWindowSize.expanded.index;
}
