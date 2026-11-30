import 'package:flutter/widgets.dart' show BuildContext;
import 'package:go_router/go_router.dart';

/// Helpers for keeping UI filter state in the route query string.
///
/// Filters are a property of the current location, not global session state:
/// putting them in the URL makes browser Back/Forward and deep links restore
/// the same view. Callers decide which values are worth encoding; a null
/// update removes the parameter.
abstract final class RouteQuery {
  const RouteQuery._();

  /// Parses an integer query parameter, or null when absent/malformed.
  static int? intValue(Map<String, String> query, String key) =>
      int.tryParse(query[key] ?? '');

  /// Replaces the current location with merged query parameters, preserving
  /// unrelated ones. `context.replace` keeps filter changes off the history
  /// stack while still making them deep-linkable.
  static void replace(
    BuildContext context, {
    Map<String, String?> updates = const <String, String?>{},
  }) {
    // Screens are also pumped standalone in widget tests, where no router is
    // installed; mirroring the filter is a no-op there.
    if (GoRouter.maybeOf(context) == null) return;
    final current = GoRouterState.of(context).uri;
    final next = <String, String>{...current.queryParameters};
    for (final entry in updates.entries) {
      if (entry.value == null) {
        next.remove(entry.key);
      } else {
        next[entry.key] = entry.value!;
      }
    }
    final uri = Uri(
      path: current.path,
      queryParameters: next.isEmpty ? null : next,
    );
    context.replace(uri.toString());
  }
}
