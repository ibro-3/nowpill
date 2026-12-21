import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/analytics_card.dart';
import '../../../domain/insights_engine.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Seven capsule bars: completion share per weekday across all habits.
///
/// The best weekday is highlighted in the primary role with its percentage;
/// the rest stay on the secondary container so one day reads as the answer.
class WeekdayBreakdownCard extends StatelessWidget {
  const WeekdayBreakdownCard({required this.stats, super.key});

  /// Monday-first weekday aggregates (see [aggregateWeekdays]).
  final List<WeekdayCompletion> stats;

  static const double _barMax = 80;

  String _weekdayLabel(AppLocalizations l10n, int weekday) => switch (weekday) {
    DateTime.monday => l10n.weekdayMon,
    DateTime.tuesday => l10n.weekdayTue,
    DateTime.wednesday => l10n.weekdayWed,
    DateTime.thursday => l10n.weekdayThu,
    DateTime.friday => l10n.weekdayFri,
    DateTime.saturday => l10n.weekdaySat,
    _ => l10n.weekdaySun,
  };

  String _weekdayFullName(AppLocalizations l10n, int weekday) =>
      switch (weekday) {
        DateTime.monday => l10n.weekdayMonday,
        DateTime.tuesday => l10n.weekdayTuesday,
        DateTime.wednesday => l10n.weekdayWednesday,
        DateTime.thursday => l10n.weekdayThursday,
        DateTime.friday => l10n.weekdayFriday,
        DateTime.saturday => l10n.weekdaySaturday,
        _ => l10n.weekdaySunday,
      };

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final hasData = stats.any((s) => s.tracked > 0);
    WeekdayCompletion? best;
    for (final stat in stats) {
      if (stat.tracked == 0) continue;
      if (best == null || (stat.rate ?? 0) > (best.rate ?? 0)) best = stat;
    }

    return AnalyticsCard(
      title: l10n.statsWeekdayBreakdown,
      icon: M3EIcons.view_day,
      child: !hasData
          ? Text(
              l10n.statsEmpty,
              style: theme.typography.baseline.bodySmall.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          : SizedBox(
              height: 124,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final stat in stats)
                    Expanded(
                      child: Semantics(
                        label:
                            '${_weekdayFullName(l10n, stat.weekday)}: '
                            '${((stat.rate ?? 0) * 100).round()}% '
                            '(${stat.completed}/${stat.tracked})',
                        excludeSemantics: true,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (stat == best)
                              Text(
                                '${((stat.rate ?? 0) * 100).round()}%',
                                maxLines: 1,
                                style: theme.typography.baseline.labelSmall
                                    .copyWith(
                                      color: theme.colorScheme.primary,
                                      fontWeight: FontWeight.w700,
                                    ),
                              )
                            else
                              const SizedBox(height: 16),
                            Container(
                              height: 8 + (stat.rate ?? 0) * _barMax,
                              margin: const EdgeInsets.symmetric(horizontal: 2),
                              decoration: BoxDecoration(
                                color: stat == best
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _weekdayLabel(l10n, stat.weekday),
                              maxLines: 1,
                              style: theme.typography.baseline.labelSmall
                                  .copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
