import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nowpill/core/router/app_router.dart';

void main() {
  List<RouteBase> flatten(List<RouteBase> routes) => [
    for (final route in routes) ...[route, ...flatten(route.routes)],
  ];

  test('all primary and deep-link routes have stable names', () {
    final router = buildRouter();
    addTearDown(router.dispose);
    final named = <String, RouteBase>{
      for (final route in flatten(router.configuration.routes))
        if (route is GoRoute && route.name != null) route.name!: route,
    };

    expect(
      named.keys,
      containsAll([
        AppRouteNames.today,
        AppRouteNames.tasks,
        AppRouteNames.habits,
        AppRouteNames.stats,
        AppRouteNames.chat,
        AppRouteNames.settings,
        AppRouteNames.search,
        AppRouteNames.archivedHabits,
        AppRouteNames.onboarding,
        AppRouteNames.habitDetail,
        AppRouteNames.taskDetail,
        AppRouteNames.settingsSection,
      ]),
    );
  });

  test('deep-link routes carry path parameters', () {
    final router = buildRouter();
    addTearDown(router.dispose);
    final routes = flatten(router.configuration.routes).whereType<GoRoute>();

    GoRoute named(String name) => routes.firstWhere((r) => r.name == name);

    // Detail routes are children of their tab branch so the shell persists.
    expect(named(AppRouteNames.habitDetail).path, ':id');
    expect(named(AppRouteNames.taskDetail).path, ':id');
    expect(named(AppRouteNames.settingsSection).path, ':section');
    expect(
      router.namedLocation(
        AppRouteNames.habitDetail,
        pathParameters: const {'id': '12'},
      ),
      '/habits/12',
    );
  });
}
