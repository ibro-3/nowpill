import '../../../domain/heatmap.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Shared screen-reader wording for heatmap day states (month + year grids).
String heatmapStateLabel(AppLocalizations l10n, HeatmapDayState state) =>
    switch (state) {
      HeatmapDayState.done => l10n.a11yHeatmapDone,
      HeatmapDayState.partial => l10n.a11yHeatmapPartial,
      HeatmapDayState.frozen => l10n.a11yHeatmapFrozen,
      HeatmapDayState.missed => l10n.a11yHeatmapMissed,
      HeatmapDayState.todayPending => l10n.a11yHeatmapPending,
      HeatmapDayState.relapsed => l10n.a11yHeatmapRelapsed,
      HeatmapDayState.paused => l10n.a11yHeatmapPaused,
      HeatmapDayState.skipped => l10n.a11yHeatmapSkipped,
      HeatmapDayState.unscheduled || HeatmapDayState.inactive => '',
    };

/// Summary label for a habit's card tile strip: how many of the tracked days
/// in the strip's window are fully done (e.g. "Read: 24 of last 35 days").
/// [total] is the tracked days in the window (days before the habit's
/// start date are not counted).
String habitTileStripSummaryLabel(
  AppLocalizations l10n, {
  required String habitName,
  required int completed,
  required int total,
}) => l10n.a11yTileStripSummary(habitName, completed, total);
