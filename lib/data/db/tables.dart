import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../domain/enums.dart';
import 'converters.dart';

/// Shared UUID generator for cross-device row identity (schema v3). Local
/// integer PKs remain the on-device keys; uuids identify rows across devices.
const Uuid syncUuid = Uuid();

/// Named groups of habits (schema v7). Routines are cosmetic + filtering;
/// they also scope planned vacations. Like task lists, names are unique.
class Routines extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get uuid => text().unique().clientDefault(syncUuid.v4)();

  IntColumn get updatedAt => integer()
      .map(const UtcMillisConverter())
      .clientDefault(() => DateTime.now().toUtc().millisecondsSinceEpoch)();

  TextColumn get name => text().withLength(min: 1, max: 100).unique()();

  /// ARGB color value.
  IntColumn get color => integer()();

  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  /// Optional time block (schema v10): minutes since midnight bounding when
  /// the routine's habits are presented. Null = unblocked.
  IntColumn get startMinute => integer().nullable()();

  /// End of the time block in minutes since midnight (schema v10). Null =
  /// unblocked.
  IntColumn get endMinute => integer().nullable()();
}

/// Habits with schedules, streaks, and freeze tokens (derived by the domain
/// engine from check-in history).
class Habits extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Cross-device identity (schema v3).
  TextColumn get uuid => text().unique().clientDefault(syncUuid.v4)();

  /// Last modification time (UTC millis) for sync merge (schema v3).
  IntColumn get updatedAt => integer()
      .map(const UtcMillisConverter())
      .clientDefault(() => DateTime.now().toUtc().millisecondsSinceEpoch)();

  TextColumn get name => text().withLength(min: 1, max: 200)();

  TextColumn get notes => text().nullable()();

  /// Key into the curated icon set (see Phase 5).
  TextColumn get iconKey => text().withDefault(const Constant('spark'))();

  /// ARGB color value.
  IntColumn get color => integer()();

  IntColumn get scheduleType => intEnum<HabitScheduleType>()();

  /// ISO weekdays (1 = Mon … 7 = Sun) for [HabitScheduleType.weekdays].
  TextColumn get weekdays => text().nullable().map(const WeekdaysConverter())();

  /// Target completions per week for [HabitScheduleType.weeklyTarget].
  IntColumn get targetPerWeek => integer().nullable()();

  /// Every-N-days interval (schema v10). Null = not an interval habit.
  IntColumn get intervalDays => integer().nullable()();

  /// Target completions per calendar month (schema v10, monthly-target
  /// habits). Null = not a monthly-target habit.
  IntColumn get targetPerMonth => integer().nullable()();

  /// Optional daily reminder time (stored as UTC millis; the time-of-day is
  /// what matters, interpreted in the device's local zone when scheduling).
  IntColumn get reminderTime =>
      integer().nullable().map(const UtcMillisConverter())();

  /// How freeze tokens are spent: auto-consume (default) or explicit manual
  /// placement. Added in schema v2. Ignored for [HabitKind.quit] habits.
  IntColumn get freezeMode =>
      intEnum<FreezeMode>().withDefault(const Constant(0))();

  /// Build (default) or quit. Quit habits derive streaks from the absence of
  /// relapses and do not use tokens. Added in schema v6.
  IntColumn get kind => intEnum<HabitKind>().withDefault(const Constant(0))();

  /// Optional routine membership (schema v7). Deleting a routine clears the
  /// link and never deletes the habit — the same soft rule as task lists.
  IntColumn get routineId => integer().nullable().references(
    Routines,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// Stable routine identity across merges (schema v7).
  TextColumn get routineUuid => text().nullable()();

  /// Optional stacking parent (schema v10): local id of the habit whose
  /// completion prompts this habit. Plain integer (no FK) — the link is a
  /// presentation prompt, not data ownership, so deleting the parent habit
  /// must not delete or null this habit's history (mirrors routine_id's soft
  /// link, minus the FK).
  IntColumn get stackAfterHabitId => integer().nullable()();

  /// Stable stacking-parent identity across merges (schema v10, mirroring
  /// [routineUuid]): the local [stackAfterHabitId] is device-private and
  /// cannot cross devices, so sync carries this uuid twin and each device
  /// remaps it to its own local id on apply.
  TextColumn get stackAfterHabitUuid => text().nullable()();

  /// Delay after the stacking parent's completion before this habit is
  /// prompted, in minutes (schema v10). Defaults to 0 (prompt immediately).
  IntColumn get stackDelayMinutes =>
      integer().nullable().withDefault(const Constant(0))();

  /// Optional numeric daily goal (schema v4, measurable habits). When set, a
  /// check-in only counts toward the streak at 100% of this amount; partial
  /// progress is UI-only. Null = classic one-tap habit.
  RealColumn get targetAmount => real().nullable()();

  IntColumn get createdAt => integer().map(const UtcMillisConverter())();

  /// Archived habits are hidden from active lists but keep their history.
  IntColumn get archivedAt =>
      integer().nullable().map(const UtcMillisConverter())();

  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// One check-in per habit per day. Dates are `yyyy-MM-dd` local-day strings
/// (timezone-proof); the unique constraint prevents double check-ins.
class HabitCheckins extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Cross-device identity (schema v3).
  TextColumn get uuid => text().unique().clientDefault(syncUuid.v4)();

  /// Last modification time (UTC millis) for sync merge (schema v3).
  IntColumn get updatedAt => integer()
      .map(const UtcMillisConverter())
      .clientDefault(() => DateTime.now().toUtc().millisecondsSinceEpoch)();

  IntColumn get habitId =>
      integer().references(Habits, #id, onDelete: KeyAction.cascade)();

  /// Parent habit uuid (schema v3) — survives merges that remap local ids.
  TextColumn get habitUuid => text()();

  /// Local calendar day, `yyyy-MM-dd`.
  TextColumn get date => text().withLength(min: 10, max: 10)();

  TextColumn get note => text().nullable()();

  /// Logged amount for measurable habits (schema v4). Null = full completion
  /// (one-tap check-ins and pre-v4 rows count as 100%).
  RealColumn get amount => real().nullable()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {habitId, date},
  ];
}

/// Explicit user-placed freezes for habits in [FreezeMode.manual]. Each row
/// spends one token to bridge a missed day (day-based: the day; weekly-target:
/// the week's Monday). Added in schema v2. Auto-mode habits ignore this table.
class HabitFreezes extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Cross-device identity (schema v3).
  TextColumn get uuid => text().unique().clientDefault(syncUuid.v4)();

  /// Last modification time (UTC millis) for sync merge (schema v3).
  IntColumn get updatedAt => integer()
      .map(const UtcMillisConverter())
      .clientDefault(() => DateTime.now().toUtc().millisecondsSinceEpoch)();

  IntColumn get habitId =>
      integer().references(Habits, #id, onDelete: KeyAction.cascade)();

  /// Parent habit uuid (schema v3) — survives merges that remap local ids.
  TextColumn get habitUuid => text()();

  /// Local calendar day (`yyyy-MM-dd`) — the missed day, or the week's Monday
  /// for weekly-target habits.
  TextColumn get date => text().withLength(min: 10, max: 10)();

  IntColumn get createdAt => integer().map(const UtcMillisConverter())();

  @override
  List<Set<Column>> get uniqueKeys => [
    {habitId, date},
  ];
}

/// Explicit user skips for a local calendar day (schema v10). A skipped day
/// is neutral: not a miss, no token spent or earned. Exactly mirrors
/// [HabitFreezes] shape; the streak engine treats skips like paused dates.
class HabitSkips extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Cross-device identity (schema v3 pattern).
  TextColumn get uuid => text().unique().clientDefault(syncUuid.v4)();

  /// Last modification time (UTC millis) for sync merge (schema v3 pattern).
  IntColumn get updatedAt => integer()
      .map(const UtcMillisConverter())
      .clientDefault(() => DateTime.now().toUtc().millisecondsSinceEpoch)();

  IntColumn get habitId =>
      integer().references(Habits, #id, onDelete: KeyAction.cascade)();

  /// Parent habit uuid (schema v3 pattern) — survives merges that remap
  /// local ids.
  TextColumn get habitUuid => text()();

  /// Local calendar day (`yyyy-MM-dd`) the user explicitly skipped.
  TextColumn get date => text().withLength(min: 10, max: 10)();

  IntColumn get createdAt => integer().map(const UtcMillisConverter())();

  @override
  List<Set<Column>> get uniqueKeys => [
    {habitId, date},
  ];
}

/// Relapse events for quit habits (schema v6). One per day: presence of a row
/// means the user broke the clean streak on that local calendar day. Absence
/// of a row means the day was clean — no check-in required.
class HabitRelapses extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get uuid => text().unique().clientDefault(syncUuid.v4)();

  IntColumn get updatedAt => integer()
      .map(const UtcMillisConverter())
      .clientDefault(() => DateTime.now().toUtc().millisecondsSinceEpoch)();

  IntColumn get habitId =>
      integer().references(Habits, #id, onDelete: KeyAction.cascade)();

  /// Parent habit uuid (schema v3) — survives merges that remap local ids.
  TextColumn get habitUuid => text()();

  /// Local calendar day of the relapse (`yyyy-MM-dd`).
  TextColumn get date => text().withLength(min: 10, max: 10)();

  TextColumn get note => text().nullable()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {habitId, date},
  ];
}

/// Planned vacation ranges (schema v6, scoped in v7). [allHabits] is true for
/// v6 rows and means "pause everything"; when false the [VacationScopes] rows
/// decide which habits are paused. Ranges are inclusive local day strings.
class VacationPeriods extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get uuid => text().unique().clientDefault(syncUuid.v4)();

  IntColumn get updatedAt => integer()
      .map(const UtcMillisConverter())
      .clientDefault(() => DateTime.now().toUtc().millisecondsSinceEpoch)();

  TextColumn get startDate => text().withLength(min: 10, max: 10)();

  TextColumn get endDate => text().withLength(min: 10, max: 10)();

  /// Pause all habits. Defaults true so v6 rows keep their meaning.
  BoolColumn get allHabits => boolean().withDefault(const Constant(true))();
}

/// A routine/habit target of a scoped vacation period (schema v7). All
/// identities are uuids so merges need no local-id remapping.
class VacationScopes extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get uuid => text().unique().clientDefault(syncUuid.v4)();

  IntColumn get updatedAt => integer()
      .map(const UtcMillisConverter())
      .clientDefault(() => DateTime.now().toUtc().millisecondsSinceEpoch)();

  TextColumn get periodUuid => text()();

  IntColumn get targetKind => intEnum<VacationTargetKind>()();

  TextColumn get targetUuid => text()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {periodUuid, targetKind, targetUuid},
  ];
}

/// One short note in the personal chat thought stream (schema v8).
///
/// Notes are messages to yourself: no parent, no thread, no attachments. The
/// local integer id is device-private; [uuid] is the cross-device identity.
class ChatNotes extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get uuid => text().unique().clientDefault(syncUuid.v4)();

  /// LWW key for sync; stamped on create and on every edit.
  IntColumn get updatedAt => integer()
      .map(const UtcMillisConverter())
      .clientDefault(() => DateTime.now().toUtc().millisecondsSinceEpoch)();

  /// Immutable creation time, used for display and date grouping.
  IntColumn get createdAt => integer().map(const UtcMillisConverter())();

  /// Note body, trimmed and capped at 4,000 characters by the repository.
  TextColumn get body => text().withLength(min: 1, max: 4000)();
}

/// Deletion markers for sync (schema v3). When a row is deleted locally its
/// uuid is recorded here so other devices drop it on merge instead of
/// resurrecting it. Never pruned — history must not come back.
class Tombstones extends Table {
  /// The uuid of the deleted row.
  TextColumn get uuid => text()();

  /// Source table name (`habits`, `habit_checkins`, …).
  TextColumn get sourceTable => text()();

  /// When the delete happened (UTC millis). LWW against surviving row copies.
  IntColumn get deletedAt => integer().map(const UtcMillisConverter())();

  /// The device that performed the delete (deterministic tiebreak).
  TextColumn get deviceId => text()();

  @override
  Set<Column> get primaryKey => {uuid};
}
