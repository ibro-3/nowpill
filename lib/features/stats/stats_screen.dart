import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/layout/app_breakpoints.dart';
import '../../core/layout/two_pane.dart';
import '../../core/motion/spring_entrance.dart';
import '../../core/motion/spring_switcher.dart';
import '../../core/router/route_query.dart';
import '../../core/widgets/analytics_card.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/app_overflow_menu.dart';
import '../../core/widgets/connected_choice_group.dart';
import '../../core/widgets/soul_illustration.dart';
import '../../domain/date_utils.dart';
import '../../domain/insights_engine.dart';
import '../../l10n/generated/app_localizations.dart';
import '../journal/daily_note_sheet.dart';
import '../shell/feature_placeholders.dart';
import '../today/widgets/today_progress_ring.dart';
import 'stats_providers.dart';
import 'widgets/habit_completion_list.dart';
import 'widgets/mood_card.dart';
import 'widgets/routine_comparison.dart';
import 'widgets/streak_leaderboard.dart';
import 'widgets/streak_risk_card.dart';
import 'widgets/trend_chart.dart';
import 'widgets/trophy_shelf_card.dart';
import 'widgets/weekday_breakdown_card.dart';
import 'widgets/weekly_bars.dart';
import 'widgets/weekly_review_card.dart';
import 'widgets/year_activity_heatmap.dart';
import 'widgets/year_share_card.dart';

/// The Stats tab: 30-day trend, weekly summary, and streak leaderboard —
/// all derived reactively from the local database.
class StatsScreen extends ConsumerStatefulWidget {
  const StatsScreen({this.initialRange, super.key});

  /// Range mirrored from `?range=90` in the route query.
  final InsightRange? initialRange;

  @override
  ConsumerState<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends ConsumerState<StatsScreen> {
  @override
  void initState() {
    super.initState();
    _applyQuery(null);
  }

  @override
  void didUpdateWidget(covariant StatsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _applyQuery(oldWidget);
  }

  /// Defer the provider write: Riverpod disallows writes during lifecycle
  /// callbacks.
  void _applyQuery(StatsScreen? old) {
    final changed = old == null
        ? widget.initialRange != null
        : old.initialRange != widget.initialRange;
    if (!changed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(statsRangeProvider.notifier)
          .set(widget.initialRange ?? InsightRange.last30Days);
    });
  }

  void _setRange(InsightRange range) {
    ref.read(statsRangeProvider.notifier).set(range);
    RouteQuery.replace(
      context,
      updates: {
        'range': range == InsightRange.last30Days
            ? null
            : range.days.toString(),
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final vm = ref.watch(statsViewModelProvider);
    final risks = ref.watch(streakRisksProvider);
    final habitInsights = vm.habitCompletion.map((entry) => entry.insight);
    final consistency = overallConsistency(habitInsights);
    final weekdayStats = aggregateWeekdays(habitInsights);

    final range = <Widget>[
      ConnectedChoiceGroup<InsightRange>(
        key: const ValueKey('stats-range'),
        values: InsightRange.values,
        labels: [l10n.statsRange30, l10n.statsRange90],
        selected: vm.range,
        onChanged: _setRange,
      ),
      const SizedBox(height: 16),
    ];
    final primary = <Widget>[
      if (!vm.hasData)
        Padding(
          padding: const EdgeInsets.only(top: 32),
          child: Column(
            children: [
              const SoulIllustration(shape: M3EShapeKind.softBurst, size: 96),
              const SizedBox(height: 16),
              Text(
                l10n.statsEmpty,
                textAlign: TextAlign.center,
                style: theme.typography.baseline.bodyLarge.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        )
      else ...[
        _ConsistencyHero(
          theme: theme,
          consistency: consistency,
          checkins: vm.totalCheckins,
          bestStreak: vm.bestStreakOverall,
        ),
        const SizedBox(height: 16),
        if (risks.isNotEmpty) ...[
          SpringEntrance(
            key: const ValueKey('stats-entrance-risk'),
            index: 0,
            child: StreakRiskCard(risks: risks),
          ),
          const SizedBox(height: 16),
        ],
        SpringEntrance(
          key: const ValueKey('stats-entrance-0'),
          index: 0,
          child: AnalyticsCard(
            title: l10n.statsLastNDays(vm.range.days),
            icon: M3EIcons.trending_up,
            child: TrendChart(trend: vm.trend),
          ),
        ),
        const SizedBox(height: 16),
        SpringEntrance(
          key: const ValueKey('stats-entrance-1'),
          index: 1,
          child: AnalyticsCard(
            title: l10n.statsWeeklySummary,
            icon: M3EIcons.bar_chart,
            child: WeeklyBars(
              weeks: vm.weeks,
              thisWeekTotal: vm.thisWeekTotal,
              lastWeekTotal: vm.lastWeekTotal,
            ),
          ),
        ),
        const SizedBox(height: 16),
        SpringEntrance(
          key: const ValueKey('stats-entrance-weekday'),
          index: 2,
          child: WeekdayBreakdownCard(stats: weekdayStats),
        ),
        const SizedBox(height: 16),
        const SpringEntrance(
          key: ValueKey('stats-entrance-mood'),
          index: 3,
          child: MoodCard(),
        ),
      ],
    ];
    final supporting = <Widget>[
      SpringEntrance(
        key: const ValueKey('stats-entrance-year-activity'),
        index: 2,
        child: YearActivityHeatmap(weeks: ref.watch(yearActivityProvider)),
      ),
      const SizedBox(height: 16),
      SpringEntrance(
        key: const ValueKey('stats-entrance-2'),
        index: 2,
        child: AnalyticsCard(
          title: l10n.statsStreakLeaderboard,
          icon: M3EIcons.leaderboard,
          child: StreakLeaderboard(entries: vm.leaderboard),
        ),
      ),
      if (vm.leaderboard.any(
        (e) => earnedTrophies(e.bestStreak).isNotEmpty,
      )) ...[
        const SizedBox(height: 16),
        SpringEntrance(
          key: const ValueKey('stats-entrance-trophies'),
          index: 3,
          child: TrophyShelfCard(entries: vm.leaderboard),
        ),
      ],
      const SizedBox(height: 16),
      SpringEntrance(
        key: const ValueKey('stats-entrance-3'),
        index: 3,
        child: AnalyticsCard(
          title: l10n.statsWeeklyReview,
          icon: M3EIcons.rate_review,
          child: WeeklyReviewCard(review: vm.review),
        ),
      ),
      const SizedBox(height: 16),
      SpringEntrance(
        key: const ValueKey('stats-entrance-4'),
        index: 4,
        child: AnalyticsCard(
          title: l10n.statsHabitCompletion,
          icon: M3EIcons.task_alt,
          child: HabitCompletionList(entries: vm.habitCompletion),
        ),
      ),
      if (vm.routineCompletion.any((entry) => entry.key != null)) ...[
        const SizedBox(height: 16),
        SpringEntrance(
          key: const ValueKey('stats-entrance-5'),
          index: 5,
          child: AnalyticsCard(
            title: l10n.statsRoutineComparison,
            icon: M3EIcons.donut_large,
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
        titleText: l10n.navStats,
        actions: [
          AppIconButton(
            key: const ValueKey('stats-journal-open'),
            variant: M3EIconButtonVariant.standard,
            icon: const Icon(M3EIcons.edit),
            tooltip: l10n.journalOpen,
            onPressed: () =>
                showDailyNoteSheet(context, date: formatDate(DateTime.now())),
          ),
          AppIconButton(
            variant: M3EIconButtonVariant.standard,
            icon: const Icon(M3EIcons.share),
            tooltip: l10n.shareYearCard,
            onPressed: () => showYearShareDialog(context),
          ),
          AppBarOverflowMenu(
            items: [
              AppOverflowItem(
                icon: M3EIcons.search,
                label: l10n.search,
                onPressed: () => openSearch(context),
              ),
              AppOverflowItem(
                icon: M3EIcons.settings_outlined,
                label: l10n.settings,
                onPressed: () => openSettings(context),
              ),
            ],
          ),
        ],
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
              resizable: true,
              resizeLabel: l10n.a11yResizePanes,
              list: feed([...range, ...primary]),
              detail: feed(supporting),
            );
          },
        ),
      ),
    );
  }
}

/// Consistency ring plus the two headline numbers: check-ins and best streak.
class _ConsistencyHero extends StatelessWidget {
  const _ConsistencyHero({
    required this.theme,
    required this.consistency,
    required this.checkins,
    required this.bestStreak,
  });

  final M3EThemeData theme;

  /// Overall completed / tracked across habits, or null without history.
  final double? consistency;
  final int checkins;
  final int bestStreak;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = theme.colorScheme;
    final percent = ((consistency ?? 0) * 100).round();

    final ring = TodayProgressRing(
      progress: consistency ?? 0,
      done: percent,
      total: 100,
      celebrate: false,
      size: 120,
      semanticsLabel: '${l10n.statsConsistency}: $percent%',
      center: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$percent%',
              style: theme.typography.emphasized.headlineMedium.copyWith(
                color: scheme.onSurface,
              ),
            ),
            Text(
              l10n.statsConsistency,
              style: theme.typography.baseline.labelSmall.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
    // M3 role pairs: a container fill always uses its matching `on *` role.
    final tiles = <Widget>[
      _HeroPill(
        theme: theme,
        value: '$checkins',
        label: l10n.statsCheckIns,
        icon: M3EIcons.check_circle,
        color: scheme.primaryContainer,
        onColor: scheme.onPrimaryContainer,
      ),
      _HeroPill(
        theme: theme,
        value: '$bestStreak',
        label: l10n.statsBestStreak,
        icon: M3EIcons.local_fire_department,
        color: scheme.secondaryContainer,
        onColor: scheme.onSecondaryContainer,
      ),
    ];

    return M3ECard(
      variant: M3ECardVariant.filled,
      padding: const EdgeInsets.all(16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Narrow panes and large text stack instead of squeezing the ring.
          if (constraints.maxWidth < 300 ||
              MediaQuery.textScalerOf(context).scale(1.0) > 1.3) {
            return Column(
              children: [
                Center(child: ring),
                const SizedBox(height: 12),
                for (final tile in tiles)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: tile,
                  ),
              ],
            );
          }
          return Row(
            children: [
              ring,
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  children: [tiles[0], const SizedBox(height: 8), tiles[1]],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A compact role-colored stat: icon, value and label in one rounded row.
class _HeroPill extends StatelessWidget {
  const _HeroPill({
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: onColor),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  maxLines: 1,
                  style: theme.typography.emphasized.titleMedium.copyWith(
                    color: onColor,
                  ),
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.baseline.labelSmall.copyWith(
                    color: onColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
