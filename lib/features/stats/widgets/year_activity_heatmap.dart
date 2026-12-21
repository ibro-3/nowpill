import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/analytics_card.dart';
import '../../../domain/stats_engine.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Cross-habit year heatmap: one column per week, alpha by completed share.
///
/// Read-only, so the whole map is one semantics node instead of 371 tiny
/// buttons: the summary says what it is and the visual carries the texture.
class YearActivityHeatmap extends StatelessWidget {
  const YearActivityHeatmap({required this.weeks, super.key});

  /// Monday-start week columns, oldest first.
  final List<YearActivityWeek> weeks;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);

    return AnalyticsCard(
      title: l10n.statsYearActivity,
      icon: M3EIcons.calendar_month_outlined,
      child: Semantics(
        container: true,
        label: l10n.a11yYearActivity,
        child: ExcludeSemantics(
          child: LayoutBuilder(
            builder: (context, constraints) {
              const gap = 2.0;
              final cell =
                  ((constraints.maxWidth - gap * (weeks.length - 1)) /
                          weeks.length)
                      .clamp(3.0, 8.0);
              return Row(
                children: [
                  for (var w = 0; w < weeks.length; w++) ...[
                    if (w > 0) const SizedBox(width: gap),
                    Column(
                      children: [
                        for (var d = 0; d < 7; d++) ...[
                          if (d > 0) const SizedBox(height: gap),
                          Container(
                            width: cell,
                            height: cell,
                            decoration: BoxDecoration(
                              color: _dayColor(weeks[w].days[d], theme),
                              borderRadius: BorderRadius.circular(1.5),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Color _dayColor(ActivityDay day, M3EThemeData theme) {
    final scheme = theme.colorScheme;
    final rate = day.rate;
    if (rate == null) return scheme.surfaceContainerLow;
    if (rate <= 0) return scheme.surfaceContainerHighest;
    return scheme.primary.withValues(alpha: 0.2 + 0.8 * rate);
  }
}
