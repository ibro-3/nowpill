import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/app_format.dart';
import '../../../domain/insights_engine.dart';
import '../../../l10n/generated/app_localizations.dart';

/// "At risk tonight": streaks whose usual completion hour is well past.
/// Rendered by the Stats screen only when the list is non-empty.
class StreakRiskCard extends StatelessWidget {
  const StreakRiskCard({required this.risks, super.key});

  final List<StreakRisk> risks;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);

    return M3ECard(
      key: const ValueKey('streak-risk-card'),
      variant: M3ECardVariant.filled,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.atRiskTitle, style: theme.typography.emphasized.titleSmall),
          const SizedBox(height: 10),
          for (final risk in risks) ...[
            Row(
              children: [
                Icon(
                  M3EIcons.local_fire_department,
                  size: 16,
                  color: scheme.tertiary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l10n.atRiskBody(
                      risk.name,
                      risk.currentStreak,
                      AppFormat.timeOfDay(context, risk.usualHour * 60),
                    ),
                    style: theme.typography.baseline.labelMedium.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            if (risk != risks.last) const SizedBox(height: 6),
          ],
        ],
      ),
    );
  }
}
