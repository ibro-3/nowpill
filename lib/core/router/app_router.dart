import 'package:flutter/widgets.dart' show GlobalKey, NavigatorState;
import 'package:go_router/go_router.dart';

import '../../domain/insights_engine.dart';
import '../../features/chat/chat_screen.dart';
import '../../features/habits/archived_habits_screen.dart';
import '../../features/habits/habit_detail_screen.dart';
import '../../features/habits/habits_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/planner/planner_screen.dart';
import '../../features/search/search_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/shell/app_shell.dart';
import '../../features/shell/not_found_screen.dart';
import '../../features/stats/stats_screen.dart';
import '../../features/tasks/task_filter.dart';
import '../../features/tasks/task_route_host.dart';
import '../../features/tasks/tasks_screen.dart';
import '../../features/today/today_screen.dart';
import 'route_query.dart';

/// Route paths and names for the primary destinations and deep links.
abstract final class AppRoutes {
  const AppRoutes._();

  static const String today = '/today';
  static const String tasks = '/tasks';
  static const String habits = '/habits';
  static const String stats = '/stats';
  static const String chat = '/chat';
  static const String settings = '/settings';
  static const String search = '/search';
  static const String onboarding = '/onboarding';
  static const String archivedHabits = '/habits/archived';
  static const String planner = '/planner';

  static const String habitDetail = '$habits/:id';
  static const String taskDetail = '$tasks/:id';
  static const String settingsSection = '$settings/:section';
}

/// Named routes, so callers never duplicate a path string.
abstract final class AppRouteNames {
  const AppRouteNames._();

  static const String today = 'today';
  static const String tasks = 'tasks';
  static const String habits = 'habits';
  static const String stats = 'stats';
  static const String chat = 'chat';
  static const String settings = 'settings';
  static const String search = 'search';
  static const String onboarding = 'onboarding';
  static const String archivedHabits = 'archivedHabits';
  static const String planner = 'planner';
  static const String habitDetail = 'habitDetail';
  static const String taskDetail = 'taskDetail';
  static const String settingsSection = 'settingsSection';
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
                pageBuilder: (context, state) =>
                    const NoTransitionPage(child: TodayScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.tasks,
                name: AppRouteNames.tasks,
                pageBuilder: (context, state) {
                  final query = state.uri.queryParameters;
                  final filter = switch (query['view']) {
                    'upcoming' => TaskFilter.upcoming,
                    'all' => TaskFilter.all,
                    'done' => TaskFilter.done,
                    _ => TaskFilter.today,
                  };
                  return NoTransitionPage(
                    child: TasksScreen(
                      initialFilter: filter,
                      initialTagId: RouteQuery.intValue(query, 'tag'),
                      initialListId: RouteQuery.intValue(query, 'list'),
                    ),
                  );
                },
                routes: [
                  // Detail pages belong to their tab's branch so the nav
                  // shell survives a deep link and Back returns to the list.
                  GoRoute(
                    path: ':id',
                    name: AppRouteNames.taskDetail,
                    builder: (context, state) {
                      final id = int.tryParse(state.pathParameters['id'] ?? '');
                      if (id == null) return const NotFoundScreen();
                      return TaskEditorRouteHost(taskId: id);
                    },
                  ),
                ],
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
                  ),
                ),
                routes: [
                  GoRoute(
                    path: ':id',
                    name: AppRouteNames.habitDetail,
                    builder: (context, state) {
                      final id = int.tryParse(state.pathParameters['id'] ?? '');
                      if (id == null) return const NotFoundScreen();
                      return HabitDetailScreen(habitId: id);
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
      GoRoute(
        path: AppRoutes.archivedHabits,
        name: AppRouteNames.archivedHabits,
        builder: (context, state) => const ArchivedHabitsScreen(),
      ),
      GoRoute(
        path: AppRoutes.planner,
        name: AppRouteNames.planner,
        builder: (context, state) => PlannerScreen(
          initialWeek: DateTime.tryParse(
            state.uri.queryParameters['week'] ?? '',
          ),
        ),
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
