/// How a habit's schedule determines which days it is due.
///
/// Stored as an integer index in the database (stable ordering — do not
/// reorder these values without a migration).
enum HabitScheduleType {
  /// Due every day.
  daily,

  /// Due on specific weekdays (see the `weekdays` column).
  weekdays,

  /// Due any day, but must be completed `targetPerWeek` times per week.
  weeklyTarget,

  /// Due every `intervalDays` days counting the anchor (creation) day.
  intervalDays,

  /// Due on specific days of the month (schema v11: a single `monthDay`).
  monthlyDays,
}

/// How a measurable habit's numeric goal is judged (schema v11).
///
/// Stored as an integer index in the database (stable ordering — do not
/// reorder these values without a migration).
enum GoalMode {
  /// The logged amount must reach the target (default).
  atLeast,

  /// The logged amount must stay at or under the target ("stay below" /
  /// cut-down habits). Elapsed unlogged due days count as met.
  atMost,
}

/// What a habit measures.
///
/// Stored as an integer index in the database (stable ordering — do not
/// reorder these values without a migration).
enum HabitKind {
  /// A positive habit: progress is a check-in, a missed day can break the
  /// streak (subject to freezes).
  build,

  /// A habit to quit: progress is the *absence* of a relapse. Days are clean
  /// by default, only relapse events are logged, and freezes do not apply.
  quit,
}

/// What a scoped vacation period targets (schema v7). Integer-indexed in the
/// DB — stable ordering, do not reorder.
enum VacationTargetKind { routine, habit }

/// Health data a habit can auto check-in from (schema v13, opt-in).
///
/// Stored as an integer index in the database (stable ordering — do not
/// reorder these values without a migration).
enum HealthMetric {
  /// Daily step count.
  steps,

  /// Active energy burned today (kcal).
  activeCalories,

  /// Hours of sleep in the night window (yesterday evening up to now).
  sleep,

  /// Minutes of workout time today.
  workoutMinutes,

  /// Distance covered today (kilometres).
  distance,
}

/// How a habit spends freeze tokens to bridge missed days.
///
/// Stored as an integer index in the database (stable ordering — do not
/// reorder these values without a migration).
enum FreezeMode {
  /// Tokens auto-consume to bridge a missed scheduled day (default). The
  /// streak engine derives freezes purely from check-in history.
  auto,

  /// Tokens are spent only when the user explicitly places a freeze on a
  /// missed day. Missed days without an explicit freeze reset the streak.
  manual,
}
