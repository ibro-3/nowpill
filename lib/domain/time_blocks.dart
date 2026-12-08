/// Pure time-of-day block logic for Today (schema v10 routines).
///
/// A routine may carry an optional block (`startMinute`/`endMinute`, minutes
/// since local midnight) bounding when its habits are presented. Blocks are
/// same-day only in v1: there is no overnight wrap, so a valid block always
/// satisfies `start < end` within a single day.
///
/// Routines with a null start or end are *unblocked*: they never become a
/// [TimeBlockDef] (see [timeBlockDefForRoutine]) and therefore never match
/// [timeBlockAt].
library;

/// One routine's time block: the half-open interval
/// `[startMinute, endMinute)` in minutes since local midnight.
class TimeBlockDef {
  const TimeBlockDef({
    required this.routineId,
    required this.name,
    required this.startMinute,
    required this.endMinute,
  });

  /// Local routine id (device-private; presentation only).
  final int routineId;

  /// Display name, copied from the routine at build time.
  final String name;

  /// Inclusive start, minutes since midnight (0…1439 for picker values).
  final int startMinute;

  /// Exclusive end, minutes since midnight.
  final int endMinute;

  /// Whether [now]'s local time of day falls in this block
  /// (`startMinute <= now < endMinute`).
  bool contains(DateTime now) {
    final minute = now.hour * 60 + now.minute;
    return startMinute <= minute && minute < endMinute;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TimeBlockDef &&
          other.routineId == routineId &&
          other.name == name &&
          other.startMinute == startMinute &&
          other.endMinute == endMinute);

  @override
  int get hashCode => Object.hash(routineId, name, startMinute, endMinute);

  @override
  String toString() =>
      'TimeBlockDef(routineId: $routineId, name: $name, '
      'startMinute: $startMinute, endMinute: $endMinute)';
}

/// Whether `[start, end)` is a usable same-day block: both endpoints inside
/// the day and `start < end` (no overnight wrap in v1).
bool isValidTimeBlockRange(int startMinute, int endMinute) =>
    startMinute >= 0 && startMinute < endMinute && endMinute <= 1440;

/// Builds a [TimeBlockDef] from persisted routine fields, or null when the
/// routine is unblocked (either endpoint null) or the range is invalid.
/// Null/invalid routines never match [timeBlockAt].
TimeBlockDef? timeBlockDefForRoutine({
  required int routineId,
  required String name,
  required int? startMinute,
  required int? endMinute,
}) {
  if (startMinute == null || endMinute == null) return null;
  if (!isValidTimeBlockRange(startMinute, endMinute)) return null;
  return TimeBlockDef(
    routineId: routineId,
    name: name,
    startMinute: startMinute,
    endMinute: endMinute,
  );
}

/// The block containing [now]'s time of day, or null when none matches.
///
/// When blocks overlap, the earliest `startMinute` wins (documented local
/// decision); ties break by earliest `endMinute`, then smallest routine id,
/// so the result is deterministic regardless of input order.
TimeBlockDef? timeBlockAt(List<TimeBlockDef> blocks, DateTime now) {
  TimeBlockDef? best;
  for (final block in blocks) {
    if (!block.contains(now)) continue;
    if (best == null || _winsOver(block, best)) best = block;
  }
  return best;
}

bool _winsOver(TimeBlockDef candidate, TimeBlockDef current) {
  if (candidate.startMinute != current.startMinute) {
    return candidate.startMinute < current.startMinute;
  }
  if (candidate.endMinute != current.endMinute) {
    return candidate.endMinute < current.endMinute;
  }
  return candidate.routineId < current.routineId;
}
