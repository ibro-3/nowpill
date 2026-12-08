import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/insights_engine.dart';
import '../../../domain/stats_engine.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Earned streak trophies per habit (best streak ≥ 7), most decorated
/// first. Rendered by Stats only when at least one habit has earned one.
class TrophyShelfCard extends StatelessWidget {
  const TrophyShelfCard({required this.entries, super.key});

  final List<LeaderboardEntry> entries;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);

    final earned = [
      for (final e in entries)
        if (earnedTrophies(e.bestStreak).isNotEmpty) e,
    ]..sort((a, b) => b.bestStreak.compareTo(a.bestStreak));
    if (earned.isEmpty) return const SizedBox.shrink();

    return M3ECard(
      key: const ValueKey('trophy-shelf-card'),
      variant: M3ECardVariant.filled,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.trophyShelfTitle,
            style: theme.typography.emphasized.titleSmall,
          ),
          const SizedBox(height: 10),
          for (final entry in earned) ...[
            Row(
              children: [
                Icon(M3EIcons.emoji_events, size: 18, color: scheme.tertiary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    entry.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.baseline.bodyMedium.copyWith(
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  l10n.trophyDays(earnedTrophies(entry.bestStreak).last),
                  style: theme.typography.emphasized.labelMedium.copyWith(
                    color: scheme.primary,
                  ),
                ),
              ],
            ),
            if (entry != earned.last) const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}
