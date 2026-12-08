import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/app_surfaces.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/heatmap.dart';
import '../../l10n/generated/app_localizations.dart';
import '../db/app_database.dart' show Habit;

/// Renders a shareable year-card image for a habit and hands it to the
/// platform share sheet.
///
/// The card is rendered off-screen: an overlay entry holding a dedicated
/// [YearShareCard] widget (never a screenshot of the live screen) is inserted
/// into the app's overlay positioned far outside the viewport, captured
/// through its [RepaintBoundary], and removed again. The service needs a
/// [BuildContext] for that overlay (the habit detail screen passes its own);
/// the temporary-directory resolver is injectable for tests.
class ShareCardService {
  ShareCardService({
    this.context,
    Future<Directory> Function()? temporaryDirectory,
  }) : _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory;

  final BuildContext? context;
  final Future<Directory> Function() _temporaryDirectory;

  /// Card logical width in dp; the PNG is captured at 2× this size.
  static const double cardWidth = 720;
  static const double _pixelRatio = 2;

  /// Renders the habit's trailing-year card (53 week columns × 7 weekday
  /// rows, week-major like `yearHeatmapWeeks`) to a PNG file and returns it.
  ///
  /// [currentStreak] / [bestStreak] ride along as optional extras because the
  /// day-state list alone cannot reproduce the streak replay (weekly and
  /// monthly targets count periods, not days).
  Future<File> renderYearCard({
    required Habit habit,
    required List<HeatmapDayState> days,
    required String yearLabel,
    required Brightness brightness,
    required M3EColorScheme scheme,
    int currentStreak = 0,
    int bestStreak = 0,
  }) async {
    final context = this.context;
    if (context == null) {
      throw StateError(
        'ShareCardService needs a BuildContext to host the off-screen card.',
      );
    }
    final overlay = Overlay.of(context);

    // Normalize to exactly 53×7: pad short lists (young habits still render
    // a full trailing year of mostly-inactive tiles) and drop extras.
    final normalized = List<HeatmapDayState>.generate(53 * 7, (i) {
      return i < days.length ? days[i] : HeatmapDayState.inactive;
    });

    final boundaryKey = GlobalKey();
    final entry = OverlayEntry(
      builder: (_) => Positioned(
        left: -10000,
        top: 0,
        child: SizedBox(
          width: cardWidth,
          child: RepaintBoundary(
            key: boundaryKey,
            child: YearShareCard(
              habitName: habit.name,
              accentColor: Color(habit.color),
              days: normalized,
              yearLabel: yearLabel,
              currentStreak: currentStreak,
              bestStreak: bestStreak,
              scheme: scheme,
              brightness: brightness,
            ),
          ),
        ),
      ),
    );
    overlay.insert(entry);
    try {
      // Let the entry lay out and paint into its boundary layer.
      await WidgetsBinding.instance.endOfFrame;
      await WidgetsBinding.instance.endOfFrame;

      final boundary =
          boundaryKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) {
        throw StateError('Year card boundary was not laid out.');
      }
      final image = await boundary.toImage(pixelRatio: _pixelRatio);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw StateError('Year card capture produced no image data.');
      }
      final bytes = byteData.buffer.asUint8List(
        byteData.offsetInBytes,
        byteData.lengthInBytes,
      );

      final dir = await _temporaryDirectory();
      await dir.create(recursive: true);
      final safeLabel = yearLabel
          .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-')
          .replaceAll(RegExp(r'^-+|-+$'), '');
      final name = safeLabel.isEmpty
          ? 'nowpill-year-card.png'
          : 'nowpill-year-card-$safeLabel.png';
      final file = File('${dir.path}/$name');
      await file.writeAsBytes(bytes, flush: true);
      return file;
    } finally {
      entry.remove();
    }
  }

  /// Shares a previously rendered card PNG through the platform share sheet.
  Future<ShareResult> shareYearCard(File file, {String? subject}) {
    return SharePlus.instance.share(
      ShareParams(
        files: [
          XFile(
            file.path,
            mimeType: 'image/png',
            name: file.uri.pathSegments.last,
          ),
        ],
        subject: subject,
      ),
    );
  }
}

/// The share-card artwork: habit name (emphasized `headlineSmall`), the
/// trailing-year label, a 53×7 tile grid reusing the habit tile-strip shading
/// rules, and current/best streak chips.
///
/// The abstract decorative shape in the header is an image element, allowed
/// on the exported card only — it never sits behind text and never appears
/// in-app. This widget is only ever rendered off-screen for capture.
class YearShareCard extends StatelessWidget {
  const YearShareCard({
    required this.habitName,
    required this.accentColor,
    required this.days,
    required this.yearLabel,
    required this.currentStreak,
    required this.bestStreak,
    required this.scheme,
    required this.brightness,
    super.key,
  });

  final String habitName;
  final Color accentColor;
  final List<HeatmapDayState> days;
  final String yearLabel;
  final int currentStreak;
  final int bestStreak;
  final M3EColorScheme scheme;
  final Brightness brightness;

  @override
  Widget build(BuildContext context) {
    final template = brightness == Brightness.dark
        ? AppTheme.dark()
        : AppTheme.light();
    return M3ETheme(
      data: M3EThemeData(colorScheme: scheme, typography: template.typography),
      child: Builder(
        builder: (context) {
          final theme = M3ETheme.of(context);
          final l10n = AppLocalizations.of(context);
          return Container(
            key: const ValueKey('share-year-card'),
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(AppShape.hero),
              border: Border.all(color: scheme.outlineVariant),
            ),
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            habitName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.typography.emphasized.headlineSmall
                                .copyWith(color: scheme.onSurface),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            yearLabel,
                            style: theme.typography.baseline.bodyMedium
                                .copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    // Decorative abstract shape: a standalone image element
                    // beside (never behind) the header text, card only.
                    M3EShapeContainer(
                      key: const ValueKey('share-card-decoration'),
                      kind: M3EShapeKind.cookie6Sided,
                      width: 56,
                      height: 56,
                      color: scheme.primaryContainer,
                      child: Center(
                        child: Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppSurfaces.fill(scheme, accentColor),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                _YearGrid(days: days, color: accentColor, scheme: scheme),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _StreakChip(
                      key: const ValueKey('share-card-current-streak-chip'),
                      label: l10n.currentStreak,
                      value: currentStreak,
                      background: scheme.tertiaryContainer,
                      foreground: scheme.onTertiaryContainer,
                      textStyle: theme.typography.baseline.labelLarge,
                    ),
                    _StreakChip(
                      key: const ValueKey('share-card-best-streak-chip'),
                      label: l10n.bestStreak,
                      value: bestStreak,
                      background: scheme.primaryContainer,
                      foreground: scheme.onPrimaryContainer,
                      textStyle: theme.typography.baseline.labelLarge,
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _StreakChip extends StatelessWidget {
  const _StreakChip({
    required this.label,
    required this.value,
    required this.background,
    required this.foreground,
    required this.textStyle,
    super.key,
  });

  final String label;
  final int value;
  final Color background;
  final Color foreground;
  final TextStyle textStyle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppShape.pill),
      ),
      child: Text(
        '$label · $value',
        style: textStyle.copyWith(color: foreground),
      ),
    );
  }
}

/// 53×7 tile grid. Shading mirrors `HabitTileStrip`: done fills pass through
/// [AppSurfaces.fill] (≥3:1), partial blends from the empty surface toward
/// the habit color, frozen tiles shrink, skipped/relapsed carry a dot, and
/// paused tiles are hollow outlines — state is never color alone.
class _YearGrid extends StatelessWidget {
  const _YearGrid({
    required this.days,
    required this.color,
    required this.scheme,
  });

  final List<HeatmapDayState> days;
  final Color color;
  final M3EColorScheme scheme;

  static const double _gap = 2;

  ({Color fill, Color? border, Color? dot, bool shrink}) _palette(
    HeatmapDayState state,
  ) {
    final empty = scheme.surfaceContainerHighest;
    const transparent = Color(0x00000000);
    switch (state) {
      case HeatmapDayState.done:
        return (
          fill: AppSurfaces.fill(scheme, color),
          border: null,
          dot: null,
          shrink: false,
        );
      case HeatmapDayState.partial:
        return (
          fill: Color.lerp(empty, color, 0.4)!,
          border: null,
          dot: null,
          shrink: false,
        );
      case HeatmapDayState.frozen:
        return (
          fill: Color.lerp(empty, color, 0.5)!,
          border: null,
          dot: null,
          shrink: true,
        );
      case HeatmapDayState.skipped:
        return (
          fill: empty,
          border: null,
          dot: scheme.onSurfaceVariant,
          shrink: false,
        );
      case HeatmapDayState.paused:
        return (
          fill: transparent,
          border: scheme.outline.withValues(alpha: 0.7),
          dot: null,
          shrink: false,
        );
      case HeatmapDayState.relapsed:
        return (
          fill: Color.lerp(empty, scheme.error, 0.55)!,
          border: null,
          dot: scheme.error,
          shrink: false,
        );
      case HeatmapDayState.missed:
        return (
          fill: Color.lerp(empty, scheme.error, 0.25)!,
          border: null,
          dot: null,
          shrink: false,
        );
      case HeatmapDayState.todayPending:
        return (
          fill: empty,
          border: AppSurfaces.fill(scheme, color),
          dot: null,
          shrink: false,
        );
      case HeatmapDayState.unscheduled:
        return (fill: empty, border: null, dot: null, shrink: false);
      case HeatmapDayState.inactive:
        return (fill: transparent, border: null, dot: null, shrink: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cell = constraints.maxWidth.isFinite
            ? ((constraints.maxWidth - _gap * 52) / 53).floorToDouble().clamp(
                4.0,
                14.0,
              )
            : 10.0;
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var w = 0; w < 53; w++) ...[
              if (w > 0) const SizedBox(width: _gap),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var d = 0; d < 7; d++) ...[
                    if (d > 0) const SizedBox(height: _gap),
                    _tile(days[w * 7 + d], w * 7 + d, cell),
                  ],
                ],
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _tile(HeatmapDayState state, int index, double cell) {
    final palette = _palette(state);
    final painted = palette.shrink ? cell * 0.65 : cell;
    return SizedBox(
      width: cell,
      height: cell,
      child: Center(
        child: Container(
          key: ValueKey('share-card-tile-$index'),
          width: painted,
          height: painted,
          decoration: BoxDecoration(
            color: palette.fill,
            borderRadius: BorderRadius.circular(
              painted >= 8 ? AppShape.xsmall : 0,
            ),
            border: palette.border != null
                ? Border.all(color: palette.border!, width: 1.2)
                : null,
          ),
          child: palette.dot != null
              ? Center(
                  child: Container(
                    width: (cell * 0.42).clamp(1.0, cell),
                    height: (cell * 0.42).clamp(1.0, cell),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: palette.dot,
                    ),
                  ),
                )
              : null,
        ),
      ),
    );
  }
}
