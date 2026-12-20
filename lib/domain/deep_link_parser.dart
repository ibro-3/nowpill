/// Pure conversion of external URIs and reminder payloads into go_router
/// locations. Kept free of Flutter imports so it can be unit-tested and used
/// from the app's root before the widget tree exists.
abstract final class AppDeepLinks {
  const AppDeepLinks._();

  /// Custom scheme registered on Android and iOS. A custom scheme needs no
  /// hosted verification files and works offline.
  static const String scheme = 'nowpill';

  /// Host used for in-app navigation URIs (`nowpill://open/habits/12`).
  static const String host = 'open';

  static String today() => '$scheme://today';

  static String habit(int id) => '$scheme://$host/habits/$id';

  static String settings([String? section]) => section == null
      ? '$scheme://$host/settings'
      : '$scheme://$host/settings/$section';

  static String search(String query) => Uri(
    scheme: scheme,
    host: host,
    path: '/search',
    queryParameters: {'q': query},
  ).toString();

  /// Runner handoff, optionally scoped to one routine.
  static String runner({int? routineId}) => routineId == null
      ? '$scheme://$host/runner'
      : '$scheme://$host/runner?routine=$routineId';

  /// Habit list, optionally filtered to one routine.
  static String habits({int? routineId}) => routineId == null
      ? '$scheme://$host/habits'
      : '$scheme://$host/habits?routine=$routineId';

  /// Maps an incoming URI (custom scheme or plain in-app path) to a route.
  /// Unknown or malformed values return null and are ignored by the bridge.
  static String? toRoute(String? input) {
    if (input == null) return null;
    final raw = input.trim();
    if (raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null) return null;

    if (uri.scheme.isEmpty) {
      // Plain relative location, e.g. '/habits/12' from an internal caller.
      if (!raw.startsWith('/')) return null;
      return _segmentsToRoute(uri.pathSegments, uri.queryParameters);
    }
    if (uri.scheme != scheme) return null;

    // Legacy iOS widget link: nowpill://today.
    if (uri.host == 'today' && uri.pathSegments.isEmpty) return '/today';
    if (uri.host != host) return null;
    return _segmentsToRoute(uri.pathSegments, uri.queryParameters);
  }

  static String? _segmentsToRoute(
    List<String> segments,
    Map<String, String> query,
  ) {
    final parts = segments.where((s) => s.isNotEmpty).toList(growable: false);
    if (parts.isEmpty) return '/today';
    String? route;
    switch (parts.first) {
      case 'today':
        route = '/today';
      case 'habits':
        if (parts.length > 2 && parts[1] == 'archived') {
          route = '/habits/archived';
        } else if (parts.length > 1 && parts[1] == 'new') {
          route = '/habits?new=1';
        } else if (parts.length > 1) {
          route = '/habits/${parts[1]}';
        } else {
          final routine = _routineQuery(query);
          route = routine == null ? '/habits' : '/habits?routine=$routine';
        }
      case 'runner':
        // Runner is started from Today's Up Next card; the query asks Today
        // to start the next routine immediately, or one specific routine.
        final routine = _routineQuery(query);
        route = routine == null
            ? '/today?runner=1'
            : '/today?runner=1&routine=$routine';
      case 'planner':
        // The planner is now a modal sheet on Today; deep links land there.
        route = '/today';
      case 'stats':
        route = '/stats';
      case 'chat':
        route = '/chat';
      case 'settings':
        route = parts.length > 1 ? '/settings/${parts[1]}' : '/settings';
      case 'search':
        final q = query['q'];
        route = q == null || q.isEmpty
            ? '/search'
            : '/search?q=${Uri.encodeComponent(q)}';
      case 'onboarding':
        route = '/onboarding';
    }
    return route;
  }

  /// A routine id from the query, or null when absent/malformed.
  static int? _routineQuery(Map<String, String> query) =>
      int.tryParse(query['routine'] ?? '');

  /// Maps a reminder payload (`habit:<id>:…`) to the entity's
  /// detail route. Done/Snooze actions are data-only and never call this.
  static String? routeForReminderPayload(String? payload) {
    if (payload == null || payload.isEmpty) return null;
    final parts = payload.split(':');
    if (parts.length < 2) return null;
    final id = int.tryParse(parts[1]);
    if (id == null) return null;
    return switch (parts[0]) {
      'habit' => '/habits/$id',
      _ => null,
    };
  }
}
