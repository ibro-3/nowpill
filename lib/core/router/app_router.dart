import 'package:flutter/widgets.dart' show GlobalKey, NavigatorState;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' show MaterialPage;

import '../../domain/date_utils.dart';
import '../../domain/insights_engine.dart';
import '../../features/chat/chat_screen.dart';
import '../../features/habits/archived_habits_screen.dart';
import '../../features/habits/habit_detail_screen.dart';
import '../../features/habits/habits_screen.dart';
import '../../features/journal/journal_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/runner/routine_runner_screen.dart';
import '../../features/search/search_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/shell/app_shell.dart';
import '../../features/shell/not_found_screen.dart';
import '../../features/stats/stats_screen.dart';
import '../../features/today/today_screen.dart';
import '../motion/container_transform.dart';
import 'route_query.dart';

/// Route paths and names for the primary destinations and deep links.
abstract final class AppRoutes {
  const AppRoutes._();

  static const String today = '/today';
  static const String habits = '/habits';
  static const String stats = '/stats';
  static const String chat = '/chat';
  static const String settings = '/settings';
  static const String search = '/search';
  static const String onboarding = '/onboarding';
  static const String archivedHabits = '/habits/archived';
  static const String routineRunner = '/runner/:routineId';
  static const String journal = '/journal';

  static const String habitDetail = '$habits/:id';
  static const String settingsSection = '$settings/:section';
}

/// Named routes, so callers never duplicate a path string.
abstract final class AppRouteNames {
  const AppRouteNames._();

  static const String today = 'today';
  static const String habits = 'habits';
  static const String stats = 'stats';
  static const String chat = 'chat';
  static const String settings = 'settings';
  static const String search = 'search';
  static const String onboarding = 'onboarding';
  static const String archivedHabits = 'archivedHabits';
  static const String habitDetail = 'habitDetail';
  static const String settingsSection = 'settingsSection';
  static const String routineRunner = 'routineRunner';
  static const String journal = 'journal';
}

/// Root navigator key. The keyboard-shortcut host sits in `MaterialApp.builder`
/// (above the router scope), so dialogs use this key to find a context inside
/// the navigator.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

/// Builds the app router: a [StatefulShellRoute] with one branch per tab
/// (state preserved across tab switches), named deep links to individual
/// entities, and a branded error page for unknown paths.
GoRouter buildRouter({GoRouterRedirect? redirect}) {
  return GoRouter(
    initialLocation: AppRoutes.today,
    navigatorKey: appNavigatorKey,
    redirect: redirect,
    errorBuilder: (context, state) => const NotFoundScreen(),
    routes: [
      // Before the shell: `/habits/archived` would otherwise be captured by
      // the Habits branch's `/habits/:id` detail route. Matching is order-
      // based, and this static deep link must win over the parameterized one.
      GoRoute(
        path: AppRoutes.archivedHabits,
        name: AppRouteNames.archivedHabits,
        builder: (context, state) => const ArchivedHabitsScreen(),
      ),
      GoRoute(
        path: AppRoutes.journal,
        name: AppRouteNames.journal,
        builder: (context, state) {
          final date = state.uri.queryParameters['date'];
          return JournalScreen(date: date ?? formatDate(DateTime.now()));
        },
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return AppShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.today,
                name: AppRouteNames.today,
                pageBuilder: (context, state) => NoTransitionPage(
                  child: TodayScreen(
                    initialRunner: state.uri.queryParameters['runner'] == '1',
                    initialRoutineId: RouteQuery.intValue(
                      state.uri.queryParameters,
                      'routine',
                    ),
                  ),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.habits,
                name: AppRouteNames.habits,
                pageBuilder: (context, state) => NoTransitionPage(
                  child: HabitsScreen(
                    initialRoutineId: RouteQuery.intValue(
                      state.uri.queryParameters,
                      'routine',
                    ),
                    initialDetailId: RouteQuery.intValue(
                      state.uri.queryParameters,
                      'habit',
                    ),
                    initialNewHabit: state.uri.queryParameters['new'] == '1',
                  ),
                ),
                routes: [
                  GoRoute(
                    path: ':id',
                    name: AppRouteNames.habitDetail,
                    pageBuilder: (context, state) {
                      final id = int.tryParse(state.pathParameters['id'] ?? '');
                      if (id == null) {
                        return const NoTransitionPage(child: NotFoundScreen());
                      }
                      // One-shot: the tapped card's badge rect, if any. A
                      // direct deep link finds nothing and uses a plain
                      // MaterialPage, so the platform page transition (the
                      // Android spring in `NowPillPageTransitions`) applies.
                      final source = ContainerTransformSources.take(id);
                      if (source == null) {
                        return MaterialPage<void>(
                          key: state.pageKey,
                          name: state.name,
                          child: HabitDetailScreen(habitId: id),
                        );
                      }
                      return ContainerTransformPage<void>(
                        key: state.pageKey,
                        name: state.name,
                        sourceRect: source.rect,
                        sourceShape: source.shape,
                        sourceColor: source.color,
                        sourceIcon: source.icon,
                        builder: (context) => HabitDetailScreen(habitId: id),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.stats,
                name: AppRouteNames.stats,
                pageBuilder: (context, state) => NoTransitionPage(
                  child: StatsScreen(
                    initialRange: state.uri.queryParameters['range'] == '90'
                        ? InsightRange.last90Days
                        : InsightRange.last30Days,
                  ),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.chat,
                name: AppRouteNames.chat,
                pageBuilder: (context, state) => NoTransitionPage(
                  child: ChatScreen(
                    autoFocusCompose:
                        state.uri.queryParameters['compose'] == '1',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.settings,
        name: AppRouteNames.settings,
        builder: (context, state) => const SettingsScreen(),
        routes: [
          GoRoute(
            path: ':section',
            name: AppRouteNames.settingsSection,
            builder: (context, state) =>
                SettingsScreen(initialSection: state.pathParameters['section']),
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.search,
        name: AppRouteNames.search,
        builder: (context, state) =>
            SearchScreen(initialQuery: state.uri.queryParameters['q']),
      ),
      // Top-level full-screen guided flow: not trapped in a shell branch.
      GoRoute(
        path: AppRoutes.routineRunner,
        name: AppRouteNames.routineRunner,
        builder: (context, state) {
          final id = int.tryParse(state.pathParameters['routineId'] ?? '');
          if (id == null) return const NotFoundScreen();
          return RoutineRunnerScreen(routineId: id);
        },
      ),
      // Top-level: the first-run flow must not be trapped inside a shell tab.
      GoRoute(
        path: AppRoutes.onboarding,
        name: AppRouteNames.onboarding,
        builder: (context, state) => const OnboardingScreen(),
      ),
    ],
  );
}
