/// One-shot streak milestones for build habits.
///
/// Streaks are derived from history, so this service only remembers which
/// milestone was last celebrated for a habit — it never stores streak state.
library;

import 'package:shared_preferences/shared_preferences.dart';

abstract final class MilestoneService {
  const MilestoneService._();

  /// Streak milestones, ascending. One year is the last rung of the ladder.
  static const milestones = <int>[7, 30, 100, 365];

  static const _keyPrefix = 'milestone.';

  /// Highest milestone crossed between [celebrated] and [streak], or null.
  static int? crossed(int streak, int celebrated) {
    for (final milestone in milestones) {
      if (milestone > celebrated && streak >= milestone) return milestone;
    }
    return null;
  }

  /// Persists the milestone so it fires once, then returns it.
  static Future<int?> consume(String habitUuid, int streak) async {
    final prefs = await SharedPreferences.getInstance();
    final key = '$_keyPrefix$habitUuid';
    final milestone = crossed(streak, prefs.getInt(key) ?? 0);
    if (milestone == null) return null;
    await prefs.setInt(key, milestone);
    return milestone;
  }
}
