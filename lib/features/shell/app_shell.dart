import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:motor/motor.dart';

import '../../core/layout/app_breakpoints.dart';
import '../../core/layout/content_pane.dart';
import '../../core/motion/ambient_backdrop.dart';
import '../../core/motion/motion_scheme_provider.dart';
import '../../core/motion/shared_axis_switcher.dart';
import '../../core/platform/haptics.dart';
import '../../core/router/app_router.dart';
import '../../data/notifications/reminder_coordinator.dart';
import '../../data/repositories/providers.dart';
import '../../data/sync/sync_providers.dart';
import '../../data/updates/update_coordinator.dart';
import '../../features/today/selected_day.dart';
import '../../features/today/today_providers.dart';
import '../../features/today/widgets/day_wrap_up_sheet.dart';
import '../../l10n/generated/app_localizations.dart';
import '../chat/voice/voice_playback.dart';
import '../habits/habit_timer_providers.dart';

/// Below this content height the rail would compete with the app bar, filter
/// chips and composer for space (e.g. a landscape phone). Those windows keep
/// the compact bar even when they are wide enough for a rail. My design
/// decision — M3 publishes width breakpoints, not height thresholds.
const double _kShortHeight = 500;

/// The four primary destinations, shared by the bar and the rail. Labels are
/// resolved from the active locale at build time.
List<_Destination> _destinations(AppLocalizations l10n) => [
  _Destination(
    label: l10n.navToday,
    icon: M3EIcons.today_outlined,
    selectedIcon: M3EIcons.today,
  ),
  _Destination(
    label: l10n.navHabits,
    icon: M3EIcons.repeat_outlined,
    selectedIcon: M3EIcons.repeat,
  ),
  _Destination(
    label: l10n.navStats,
    icon: M3EIcons.insights_outlined,
    selectedIcon: M3EIcons.insights,
  ),
  _Destination(
    label: l10n.navChat,
    icon: M3EIcons.chat_bubble_outline,
    selectedIcon: M3EIcons.chat_bubble,
  ),
];

/// Secondary destinations revealed by the expanded rail (M3's replacement
/// for a navigation drawer). They stay out of the compact bar and collapsed
/// rail, which remain limited to the four primary tabs.
List<_SecondaryDestination> _secondaryDestinations(AppLocalizations l10n) => [
  _SecondaryDestination(
    label: l10n.search,
    icon: M3EIcons.search_outlined,
    selectedIcon: M3EIcons.search,
    route: AppRoutes.search,
  ),
];

class _Destination {
  const _Destination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

class _SecondaryDestination {
  const _SecondaryDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.route,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final String route;
}

/// Adaptive navigation shell around the go_router [StatefulNavigationShell].
///
/// Compact windows get an [M3ENavigationBar]; medium-and-larger windows get an
/// [M3ENavigationRail]. Both drive the same branch selection, so tab state is
/// preserved across switches and across the adaptive layout change.
///
/// Also owns the reminder lifecycle: it activates the `ReminderCoordinator`
/// for the shell's lifetime and reschedules on app resume, so occurrences
/// that elapsed while backgrounded are rolled forward and a newly granted
/// exact-alarm access takes effect.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with WidgetsBindingObserver {
  /// Branch index of the To me (chat) destination.
  static const int _chatBranch = 3;

  /// A wrap-up check is queued or the sheet is open; further triggers are
  /// ignored until it closes.
  bool _wrapUpCheckPending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _runDailyBackup();
    // Opt-in health auto check-in: no-op unless a habit uses it and the
    // platform supports it (guarded inside the service).
    unawaited(ref.read(healthAutoCheckinProvider).run());
    // Timers persist across app kills: settle finished or abandoned sessions.
    unawaited(_reconcileTimers());
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The IndexedStack keeps the chat branch alive, so ChatScreen is never
    // disposed on a tab switch and cannot stop its own playback. Stop it
    // here, where the branch actually changes.
    if (oldWidget.navigationShell.currentIndex == _chatBranch &&
        widget.navigationShell.currentIndex != _chatBranch) {
      _stopChatPlayback();
    }
  }

  void _stopChatPlayback() {
    try {
      if (ref.read(voicePlaybackProvider.exists)) {
        unawaited(ref.read(voicePlaybackProvider).stop());
      }
    } catch (_) {
      // The provider container may already be tearing down.
    }
  }

  /// Fire-and-forget daily snapshot (Phase 20). Guarded inside the service;
  /// a failing backup never affects the app.
  Future<void> _runDailyBackup() async {
    try {
      final service = await ref.read(autoBackupServiceProvider.future);
      await service.runDailyBackup();
    } catch (_) {
      // Documents dir unavailable (tests): skip silently.
    }
  }

  /// Settles persisted timer sessions on start/resume: a finished one logs
  /// exactly one check-in, an unfinished one from a previous day is dropped.
  /// Best-effort: a preferences or database failure never affects the shell.
  Future<void> _reconcileTimers() async {
    try {
      await ref.read(habitTimerProvider.notifier).reconcile(DateTime.now());
    } catch (_) {
      // Guarded: the timer engine is a convenience, not a critical path.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Fire-and-forget: rescheduling is guarded and must never block the UI.
      unawaited(ref.read(reminderCoordinatorProvider).rescheduleAll());
      // Pick up remote changes that landed while backgrounded.
      ref.read(syncCoordinatorProvider).scheduleSync();
      // Pick up notification-action writes made in the background isolate.
      refreshDatabaseStreams(ref.read(appDatabaseProvider));
      // Health totals accrued while backgrounded (or a newly granted
      // permission) take effect on return.
      unawaited(ref.read(healthAutoCheckinProvider).run());
      // Timer sessions may have finished (target alarm) or crossed midnight
      // while away.
      unawaited(_reconcileTimers());
      // Today stays alive while backgrounded, so its one-shot initState check
      // cannot catch a ritual that became due while the app was away.
      _maybeShowWrapUp();
    }
  }

  /// Offers the evening wrap-up after a resume or a Today re-selection.
  ///
  /// The shell keeps every branch alive in an IndexedStack, so Today's
  /// `initState` check runs once per session. These triggers let a resident
  /// app catch the ritual when the hour arrives. The sheet owns the
  /// hour/once-a-day/enabled gates, and only the active Today branch asks.
  void _maybeShowWrapUp() {
    if (_wrapUpCheckPending) return;
    _wrapUpCheckPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (!mounted || widget.navigationShell.currentIndex != 0) return;
        await DayWrapUpSheet.maybeShow(context, ref);
      } finally {
        _wrapUpCheckPending = false;
      }
    });
    // Lifecycle callbacks do not necessarily have a frame queued.
    WidgetsBinding.instance.scheduleFrame();
  }

  void _onDestinationSelected(int index, {required bool expanded}) {
    final haptics = ref.read(hapticsProvider);
    if (index < 4) {
      haptics.selection();
      // Tapping Today always returns the dashboard to the real today.
      if (index == 0) {
        ref.read(selectedDayProvider.notifier).resetToToday();
      }
      widget.navigationShell.goBranch(
        index,
        // Tapping the active tab again pops to its root.
        initialLocation: index == widget.navigationShell.currentIndex,
      );
      // Re-tapping Today is the other way a resident app reaches the ritual:
      // the branch is not recreated, so Today's initState never runs again.
      if (index == 0) _maybeShowWrapUp();
      return;
    }
    if (!expanded) return;
    final secondary = _secondaryDestinations(AppLocalizations.of(context));
    final position = index - 4;
    if (position < secondary.length) {
      haptics.selection();
      context.push(secondary[position].route);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Activate the reactive reminder scheduler for the lifetime of the shell.
    ref.watch(reminderCoordinatorProvider);
    // Keep the home-screen widget in sync with the data.
    ref.watch(widgetSnapshotControllerProvider);
    // Activate file sync (idle until enabled in Settings).
    ref.watch(syncCoordinatorProvider);
    // Activate GitHub release checks (startup/manual/periodic per settings).
    ref.watch(updateCoordinatorProvider);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        // Short landscape windows keep the bottom bar: a rail would eat the
        // vertical space the app bar, filters and composer need.
        final useRail =
            width >= AppBreakpoints.compactMax &&
            constraints.maxHeight >= _kShortHeight;
        // M3 says an expanded rail is best suited to large/extra-large
        // windows. Keep secondary destinations reachable at 840–1199dp even
        // though the rail itself is collapsed there.
        final expanded = width >= AppBreakpoints.largeMin;
        final showSecondary = width >= AppBreakpoints.mediumMax;
        final index = widget.navigationShell.currentIndex;
        final l10n = AppLocalizations.of(context);
        final railTheme = M3ETheme.of(context);
        final destinations = _destinations(l10n);
        final secondary = _secondaryDestinations(l10n);

        // Badges are reserved for the compact bottom bar. On an expanded
        // rail they sit beside labels and make items different widths, so
        // rail destinations carry no badge; counts remain visible on Today.
        final today = ref.watch(todayViewModelProvider);
        final badgeCounts = <int, int>{1: today.habits.length};
        int? badgeFor(int destination) {
          final count = badgeCounts[destination] ?? 0;
          return count > 0 ? count : null;
        }

        // The branch keeps its state (IndexedStack); only the incoming
        // content slides and fades, from the edge the tab came from. Cap its
        // width so wide windows don't stretch every card and text block
        // across the whole screen.
        final branch = SharedAxisSwitcher(
          switchKey: index,
          index: index,
          child: AppContentPane(child: widget.navigationShell),
        );
        Widget withBackdrop(Widget child) => Stack(
          children: [
            const Positioned.fill(child: AmbientBackdrop()),
            child,
          ],
        );

        if (useRail) {
          return Scaffold(
            body: Row(
              children: [
                M3ENavigationRail(
                  type: expanded
                      ? M3ENavigationRailType.expanded
                      : M3ENavigationRailType.collapsed,
                  selectedIndex: index,
                  onDestinationSelected: (i) =>
                      _onDestinationSelected(i, expanded: showSecondary),
                  leading: const _RailBrand(),
                  expandTooltip: l10n.railExpand,
                  collapseTooltip: l10n.railCollapse,
                  // Top alignment matches the leading brand mark and M3's
                  // menu/FAB rule; centred items read as inconsistent here.
                  alignment: M3ENavigationRailAlignment.top,
                  // Pin the expanded rail width so every item container has
                  // the same footprint (220dp is M3's minimum expanded rail).
                  expandedWidth: 220,
                  sections: [
                    M3ENavigationRailSection(
                      destinations: [
                        for (var i = 0; i < destinations.length; i++)
                          M3ENavigationRailDestination(
                            icon: _NavIconWiggle(
                              selected: i == index,
                              icon: destinations[i].icon,
                              selectedIcon: destinations[i].selectedIcon,
                            ),
                            selectedIcon: _NavIconWiggle(
                              selected: i == index,
                              icon: destinations[i].icon,
                              selectedIcon: destinations[i].selectedIcon,
                            ),
                            label: destinations[i].label,
                            short: false,
                          ),
                      ],
                    ),
                    if (showSecondary)
                      M3ENavigationRailSection(
                        header: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          child: Text(
                            l10n.railMore,
                            style: railTheme.typography.baseline.labelSmall
                                .copyWith(
                                  color: railTheme.colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ),
                        destinations: [
                          for (var i = 0; i < secondary.length; i++)
                            M3ENavigationRailDestination(
                              // Same icon widget as the primary section, so
                              // selection feedback and item height match.
                              icon: _NavIconWiggle(
                                selected: destinations.length + i == index,
                                icon: secondary[i].icon,
                                selectedIcon: secondary[i].selectedIcon,
                              ),
                              selectedIcon: _NavIconWiggle(
                                selected: destinations.length + i == index,
                                icon: secondary[i].icon,
                                selectedIcon: secondary[i].selectedIcon,
                              ),
                              label: secondary[i].label,
                              short: false,
                            ),
                        ],
                      ),
                  ],
                ),
                Expanded(child: withBackdrop(branch)),
              ],
            ),
          );
        }

        return Scaffold(
          body: withBackdrop(branch),
          // The bar sizes itself from its content (which scales with the
          // system text size) and adds the bottom safe-area inset internally.
          // A fixed height clipped labels on devices with a bottom inset.
          bottomNavigationBar: M3ENavigationBar(
            selectedIndex: index,
            onDestinationSelected: (i) =>
                _onDestinationSelected(i, expanded: false),
            destinations: [
              for (var i = 0; i < destinations.length; i++)
                M3ENavigationBarDestination(
                  icon: _NavIconWiggle(
                    selected: i == index,
                    icon: destinations[i].icon,
                    selectedIcon: destinations[i].selectedIcon,
                  ),
                  selectedIcon: _NavIconWiggle(
                    selected: i == index,
                    icon: destinations[i].icon,
                    selectedIcon: destinations[i].selectedIcon,
                  ),
                  label: destinations[i].label,
                  // M3 hides a badge once its destination is selected.
                  badgeCount: i == index ? null : badgeFor(i),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Compact brand mark for the expanded rail. A single shape container is used
/// as an icon crop — never behind text-heavy content (M3 shape guidance).
class _RailBrand extends StatelessWidget {
  const _RailBrand();

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          M3EShapeContainer(
            kind: M3EShapeKind.cookie6Sided,
            width: 36,
            height: 36,
            color: theme.colorScheme.primaryContainer,
            child: Icon(
              M3EIcons.today,
              size: 20,
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
        ],
      ),
    );
  }
}

/// Identity for the nav icon's one-shot tilt.
final Track<double> _tiltTrack = Track(
  const SingleMotionConverter(),
  initial: 0,
  debugLabel: 'nav-icon-wiggle',
);

/// Nav icons already get M3E's small scale pop. This adds a one-shot tilt on
/// top — enough to feel alive, not enough to distract from the label. Reduced
/// motion skips it entirely.
class _NavIconWiggle extends StatefulWidget {
  const _NavIconWiggle({
    required this.selected,
    required this.icon,
    required this.selectedIcon,
  });

  final bool selected;
  final IconData icon;
  final IconData selectedIcon;

  @override
  State<_NavIconWiggle> createState() => _NavIconWiggleState();
}

class _NavIconWiggleState extends State<_NavIconWiggle>
    with SingleTickerProviderStateMixin {
  late final TrackController _tilt = TrackController(
    vsync: this,
    // Programmatic one-shot: a jump back to 0 must not carry momentum into the
    // next tilt.
    velocityTracking: const VelocityTracking.off(),
  );

  @override
  void didUpdateWidget(covariant _NavIconWiggle oldWidget) {
    super.didUpdateWidget(oldWidget);
    final tokens = MotionScope.of(context);
    if (!oldWidget.selected && widget.selected && !tokens.reduced) {
      _tilt.animate([
        _tiltTrack([
          for (final value in const [0.0, -1.0, 0.55, 0.0])
            TrackStep.to(value, motion: tokens.spatialFast),
        ]),
      ]);
    }
  }

  @override
  void dispose() {
    _tilt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _tilt,
      builder: (context, _) => Transform.rotate(
        // −1 → +0.55 → 0 maps to ≈ −8° → +4.4° → 0°.
        angle: _tilt.value(_tiltTrack) * 0.14,
        child: Icon(widget.selected ? widget.selectedIcon : widget.icon),
      ),
    );
  }
}
