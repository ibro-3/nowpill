import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/layout/app_breakpoints.dart';
import '../../core/layout/two_pane.dart';
import '../../core/motion/spring_entrance.dart';
import '../../core/motion/spring_switcher.dart';
import '../../core/widgets/connected_choice_group.dart';
import '../../domain/insights_engine.dart';
import '../../l10n/generated/app_localizations.dart';
import '../shell/feature_placeholders.dart';
import '../today/widgets/floating_pills.dart';
import 'stats_providers.dart';
import 'widgets/habit_completion_list.dart';
import 'widgets/routine_comparison.dart';
import 'widgets/streak_leaderboard.dart';
import 'widgets/tag_donut.dart';
import 'widgets/trend_chart.dart';
import 'widgets/weekly_bars.dart';
import 'widgets/weekly_review_card.dart';

/// The Stats tab: 30-day trend, weekly summary, streak leaderboard, and tag
/// donut — all derived reactively from the local database.
class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final vm = ref.watch(statsViewModelProvider);

    final range = <Widget>[
      ConnectedChoiceGroup<InsightRange>(
        key: const ValueKey('stats-range'),
        values: InsightRange.values,
        labels: [l10n.statsRange30, l10n.statsRange90],
        selected: vm.range,
        onChanged: ref.read(statsRangeProvider.notifier).set,
      ),
      const SizedBox(height: 16),
    ];
    final primary = <Widget>[
      if (!vm.hasData)
        Padding(
          padding: const EdgeInsets.only(top: 32),
          child: FloatingPills(
            icon: M3EIcons.insights,
            message: l10n.statsEmpty,
          ),
        )
      else ...[
        _SummaryRow(
          theme: theme,
          checkins: vm.totalCheckins,
          tasksDone: vm.totalTasksDone,
          bestStreak: vm.bestStreakOverall,
        ),
        const SizedBox(height: 16),
        SpringEntrance(
          key: const ValueKey('stats-entrance-0'),
          index: 0,
          child: _StatsCard(
            theme: theme,
            title: l10n.statsLastNDays(vm.range.days),
            child: TrendChart(trend: vm.trend),
          ),
        ),
        const SizedBox(height: 16),
        SpringEntrance(
          key: const ValueKey('stats-entrance-1'),
          index: 1,
          child: _StatsCard(
            theme: theme,
            title: l10n.statsWeeklySummary,
            child: WeeklyBars(
              weeks: vm.weeks,
              thisWeekTotal: vm.thisWeekTotal,
              lastWeekTotal: vm.lastWeekTotal,
            ),
          ),
        ),
      ],
    ];
    final supporting = <Widget>[
      SpringEntrance(
        key: const ValueKey('stats-entrance-2'),
        index: 2,
        child: _StatsCard(
          theme: theme,
          title: l10n.statsStreakLeaderboard,
          child: StreakLeaderboard(entries: vm.leaderboard),
        ),
      ),
      const SizedBox(height: 16),
      SpringEntrance(
        key: const ValueKey('stats-entrance-3'),
        index: 3,
        child: _StatsCard(
          theme: theme,
          title: l10n.statsTasksByTag,
          child: TagDonut(slices: vm.tagSlices),
        ),
      ),
      const SizedBox(height: 16),
      SpringEntrance(
        key: const ValueKey('stats-entrance-4'),
        index: 4,
        child: _StatsCard(
          theme: theme,
          title: l10n.statsWeeklyReview,
          child: WeeklyReviewCard(review: vm.review),
        ),
      ),
      const SizedBox(height: 16),
      SpringEntrance(
        key: const ValueKey('stats-entrance-5'),
        index: 5,
        child: _StatsCard(
          theme: theme,
          title: l10n.statsHabitCompletion,
          child: HabitCompletionList(entries: vm.habitCompletion),
        ),
      ),
      if (vm.routineCompletion.any((entry) => entry.key != null)) ...[
        const SizedBox(height: 16),
        SpringEntrance(
          key: const ValueKey('stats-entrance-6'),
          index: 6,
          child: _StatsCard(
            theme: theme,
            title: l10n.statsRoutineComparison,
            child: RoutineComparison(entries: vm.routineCompletion),
          ),
        ),
      ],
    ];

    Widget feed(List<Widget> children) => ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: children,
    );

    return Scaffold(
      // The shell paints the shared ambient backdrop behind the branch.
      backgroundColor: Colors.transparent,
      appBar: M3EAppBar.top(
        // Keep the ambient backdrop continuous behind the bar.
        backgroundColor: Colors.transparent,
        titleText: l10n.navStats,
        actions: const [SearchAction(), SettingsAction()],
      ),
      // Range changes replay a spring fade-through on the whole scroll view.
      body: SpringSwitcher(
        switchKey: vm.range,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = AppBreakpoints.ofWidth(constraints.maxWidth);
            if (size == AppWindowSize.compact || size == AppWindowSize.medium) {
              return feed([...range, ...primary, ...supporting]);
            }
            // M3 supporting-pane layout at expanded widths: chart-focused
            // primary pane plus a fixed rankings/review pane.
            return AppTwoPane(
              list: feed([...range, ...primary]),
              detail: feed(supporting),
            );
          },
        ),
      ),
    );
  }
}

/// Three headline numbers: total check-ins, tasks done, best streak.
class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.theme,
    required this.checkins,
    required this.tasksDone,
    required this.bestStreak,
  });

  final M3EThemeData theme;
  final int checkins;
  final int tasksDone;
  final int bestStreak;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = theme.colorScheme;
    // M3 role pairs: a container fill always uses its matching `on *` role.
    final tiles = <Widget>[
      _SummaryTile(
        theme: theme,
        value: '$checkins',
        label: l10n.statsCheckIns,
        icon: M3EIcons.check_circle,
        color: scheme.primaryContainer,
        onColor: scheme.onPrimaryContainer,
      ),
      _SummaryTile(
        theme: theme,
        value: '$tasksDone',
        label: l10n.statsTasksDone,
        icon: M3EIcons.task_alt,
        color: scheme.tertiaryContainer,
        onColor: scheme.onTertiaryContainer,
      ),
      _SummaryTile(
        theme: theme,
        value: '$bestStreak',
        label: l10n.statsBestStreak,
        icon: M3EIcons.local_fire_department,
        color: scheme.secondaryContainer,
        onColor: scheme.onSecondaryContainer,
      ),
    ];
    // Three equal columns get cramped with large text: stack them instead.
    final showAsColumn =
        MediaQuery.textScalerOf(context).scale(1.0) > 1.3 ||
        MediaQuery.sizeOf(context).width < 360;
    if (showAsColumn) {
      return Column(
        children: [
          for (final tile in tiles)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: tile),
        ],
      );
    }
    return Row(
      children: [
        for (var i = 0; i < tiles.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(child: tiles[i]),
        ],
      ],
    );
  }
}

class _SummaryTile extends StatelessWidget {
  const _SummaryTile({
    required this.theme,
    required this.value,
    required this.label,
    required this.icon,
    required this.color,
    required this.onColor,
  });

  final M3EThemeData theme;
  final String value;
  final String label;
  final IconData icon;
  final Color color;
  final Color onColor;

  @override
  Widget build(BuildContext context) {
    return M3ECard(
      variant: M3ECardVariant.filled,
      color: color,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: onColor),
          const SizedBox(height: 8),
          Text(
            value,
            style: theme.typography.emphasized.headlineSmall.copyWith(
              color: onColor,
            ),
          ),
          Text(
            label,
            style: theme.typography.emphasized.labelSmall.copyWith(
              color: onColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatsCard extends StatelessWidget {
  const _StatsCard({
    required this.theme,
    required this.title,
    required this.child,
  });

  final M3EThemeData theme;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return M3ECard(
      variant: M3ECardVariant.filled,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.typography.emphasized.titleMedium.copyWith(
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}
