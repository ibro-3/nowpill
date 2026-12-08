/// Device clocks are trusted; skew is a documented caveat, not corrected.
library;

import 'dart:convert';

/// Pure last-write-wins merge for cross-device sync (v0.3.0).
///
/// Operates on normalized v3 envelope JSON (see `ExportEnvelope`): every row
/// carries a `uuid` + `updatedAt`, child rows carry parent uuid references,
/// and deletions are recorded as tombstones. No Flutter or database imports —
/// the whole merge is deterministic and unit-testable, like the streak replay.
///
/// Rules (all deterministic, independent of input order):
///  * Per uuid, the copy with the greatest `updatedAt` wins; ties break by a
///    symmetric content hash (device-private `id` excluded) so every device
///    picks the same winner and the merged state is a fixed point.
///  * A tombstone kills its uuid when `deletedAt >= updatedAt` (at equal
///    timestamps the delete wins). A strictly newer row copy survives —
///    an edit after a delete resurrects the row on every device.
///  * Child rows whose parent uuid did not survive are dropped (orphans).
///  * Natural-key duplicates (check-in / freeze / skip per habit+day)
///    collapse to the newest copy.
///  * Tables outside the current schema (e.g. tasks in a pre-v9 envelope)
///    are ignored entirely.
///
/// Device clocks are trusted; skew is a documented caveat, not corrected.

/// Row tables in the envelope's `data` object, parents before children.
/// `routines` is a soft parent: a habit may reference it by uuid, but a
/// missing routine never removes the habit (the link is simply cleared).
const List<String> kSyncParentTables = [
  'habits',
  'routines',
  'vacations',
  'chatNotes',
];
const List<String> kSyncChildTables = [
  'checkins',
  'freezes',
  'skips',
  'relapses',
  'vacationScopes',
];

/// Parent-uuid field → parent table, per child table.
const Map<String, Map<String, String>> kSyncParentRefs = {
  'checkins': {'habitUuid': 'habits'},
  'freezes': {'habitUuid': 'habits'},
  'skips': {'habitUuid': 'habits'},
  'relapses': {'habitUuid': 'habits'},
  // The scope target is polymorphic (routine or habit) and is handled by a
  // dedicated step after name dedupe, not by this static parent map.
  'vacationScopes': {'periodUuid': 'vacations'},
};

/// Full current-schema (v10) key set per row table. Older envelopes (e.g. a
/// pre-v9 device's file) omit columns added later; rows are
/// normalized to these keys (missing → null) before merging so a missing key
/// and an explicit null compare equal. Without this, a v4 device would see
/// its own row as "changed" against an older copy every cycle and rewrite it
/// forever (a sync feedback loop).
const Map<String, List<String>> kSyncRowKeys = {
  'habits': [
    'id',
    'uuid',
    'updatedAt',
    'name',
    'notes',
    'iconKey',
    'color',
    'scheduleType',
    'weekdays',
    'targetPerWeek',
    'reminderTime',
    'freezeMode',
    'kind',
    'routineId',
    'routineUuid',
    'intervalDays',
    'targetPerMonth',
    'stackAfterHabitId',
    'stackAfterHabitUuid',
    'stackDelayMinutes',
    'targetAmount',
    'createdAt',
    'archivedAt',
    'sortOrder',
  ],
  'checkins': [
    'id',
    'uuid',
    'updatedAt',
    'habitId',
    'habitUuid',
    'date',
    'note',
    'amount',
  ],
  'freezes': [
    'id',
    'uuid',
    'updatedAt',
    'habitId',
    'habitUuid',
    'date',
    'createdAt',
  ],
  'relapses': [
    'id',
    'uuid',
    'updatedAt',
    'habitId',
    'habitUuid',
    'date',
    'note',
  ],
  // Envelope key for the DB `habit_skips` table (mirrors `checkins` etc.).
  'skips': [
    'id',
    'uuid',
    'updatedAt',
    'habitId',
    'habitUuid',
    'date',
    'createdAt',
  ],
  'routines': [
    'id',
    'uuid',
    'updatedAt',
    'name',
    'color',
    'sortOrder',
    'startMinute',
    'endMinute',
  ],
  'vacations': ['id', 'uuid', 'updatedAt', 'startDate', 'endDate', 'allHabits'],
  'vacationScopes': [
    'id',
    'uuid',
    'updatedAt',
    'periodUuid',
    'targetKind',
    'targetUuid',
  ],
  'chatNotes': ['id', 'uuid', 'updatedAt', 'createdAt', 'body'],
  'tombstones': ['uuid', 'sourceTable', 'deletedAt', 'deviceId'],
};

/// Tombstone `sourceTable` values for tables removed in v9.
const Set<String> _removedSourceTables = {
  'tasks',
  'subtasks',
  'task_lists',
  'tags',
  'task_tags',
};

/// Returns [row] with every current-schema key present (missing → null).
/// Unknown keys are preserved. Pure; never mutates the input.
Map<String, Object?> normalizeSyncRow(String table, Map<String, Object?> row) {
  final keys = kSyncRowKeys[table];
  if (keys == null) return row;
  final result = Map<String, Object?>.from(row);
  for (final key in keys) {
    result.putIfAbsent(key, () => null);
  }
  return result;
}

/// What the merge did, for the sync status UI and tests.
class SyncMergeStats {
  const SyncMergeStats({
    this.conflictsResolved = 0,
    this.deletedByTombstone = 0,
    this.orphansDropped = 0,
    this.duplicatesMerged = 0,
  });

  /// Uuids that had more than one distinct surviving copy (LWW applied).
  final int conflictsResolved;

  /// Row copies dropped because a tombstone won.
  final int deletedByTombstone;

  /// Child rows dropped because their parent did not survive.
  final int orphansDropped;

  /// Natural-key / tag-name duplicates collapsed.
  final int duplicatesMerged;

  bool get changedAnything =>
      conflictsResolved > 0 ||
      deletedByTombstone > 0 ||
      orphansDropped > 0 ||
      duplicatesMerged > 0;
}

/// The merged envelope (v3 JSON) plus a summary of what happened.
class SyncMergeResult {
  const SyncMergeResult({required this.envelope, required this.stats});

  final Map<String, Object?> envelope;
  final SyncMergeStats stats;
}

/// A candidate row copy together with the device that produced it.
class _Candidate {
  _Candidate(this.row, this.deviceId);

  final Map<String, Object?> row;
  final String deviceId;

  String get uuid => row['uuid'] as String;
  int get updatedAt => (row['updatedAt'] as int?) ?? 0;
}

/// Merges normalized v3 envelopes (typically: this device's state plus every
/// other device's file in the sync folder) into one converged envelope.
///
/// [deviceId] labels the output envelope (the device applying the merge);
/// [now] stamps its `exportedAt`. Inputs are never mutated.
SyncMergeResult mergeEnvelopes({
  required List<Map<String, Object?>> envelopes,
  required String deviceId,
  required DateTime now,
}) {
  var conflicts = 0;
  var deletedByTombstone = 0;
  var orphansDropped = 0;
  var duplicatesMerged = 0;

  // --- 1. Union tombstones: greatest deletedAt wins (tie: deviceId). ---
  // Tombstones for tables removed in v9 (tasks and satellites) are pruned:
  // nothing can resurrect those rows, and converged files should not carry
  // their uuids forever.
  final tombstones = <String, Map<String, Object?>>{};
  for (final env in envelopes) {
    for (final t in _rows(env, 'tombstones')) {
      if (_removedSourceTables.contains(t['sourceTable'])) continue;
      final uuid = t['uuid'] as String?;
      if (uuid == null || uuid.isEmpty) continue;
      final current = tombstones[uuid];
      if (current == null ||
          _compareTombstones(t, current, _deviceId(env), _deviceIdOf(current)) >
              0) {
        tombstones[uuid] = t;
      }
    }
  }

  // --- 2. LWW per uuid across all row tables. ---
  final winners = <String, Map<String, _Candidate>>{};
  for (final table in [...kSyncParentTables, ...kSyncChildTables]) {
    final byUuid = <String, _Candidate>{};
    for (final env in envelopes) {
      final sourceDevice = _deviceId(env);
      // Legacy v10 files written before the uuid twin existed carry only
      // the device-private stackAfterHabitId. Derive the uuid from the
      // same envelope's habit rows (local id -> uuid) so the link still
      // merges; rows from current builds already carry the twin.
      Map<int, String>? localHabitUuids;
      if (table == 'habits') {
        localHabitUuids = {
          for (final r in _rows(env, 'habits'))
            if (r['id'] is int && r['uuid'] is String)
              r['id'] as int: r['uuid'] as String,
        };
      }
      for (final row in _rows(env, table)) {
        final uuid = row['uuid'] as String?;
        if (uuid == null || uuid.isEmpty) continue;
        var effectiveRow = row;
        if (table == 'habits' &&
            row['stackAfterHabitUuid'] == null &&
            row['stackAfterHabitId'] is int) {
          final derived = localHabitUuids?[row['stackAfterHabitId']];
          if (derived != null) {
            effectiveRow = {...row, 'stackAfterHabitUuid': derived};
          }
        }
        final candidate = _Candidate(effectiveRow, sourceDevice);
        final current = byUuid[uuid];
        if (current == null) {
          byUuid[uuid] = candidate;
        } else {
          if (_canonical(current.row) != _canonical(candidate.row)) {
            conflicts++;
          }
          if (_compareCandidates(candidate, current) > 0) {
            byUuid[uuid] = candidate;
          }
        }
      }
    }

    // --- 3. Tombstone filter: delete wins at equal timestamps. ---
    byUuid.removeWhere((uuid, candidate) {
      final tomb = tombstones[uuid];
      if (tomb == null) return false;
      final deletedAt = (tomb['deletedAt'] as int?) ?? 0;
      if (deletedAt >= candidate.updatedAt) {
        deletedByTombstone++;
        return true;
      }
      return false;
    });

    winners[table] = byUuid;
  }

  // --- 4. Routine-name dedupe (unique locally). Habits' routineUuid and
  // routine-scoped vacation targets that referenced a loser follow the winner.
  {
    final byName = <String, List<_Candidate>>{};
    for (final c in winners['routines']!.values) {
      final name = c.row['name'] as String? ?? '';
      (byName[name] ??= []).add(c);
    }
    for (final group in byName.values) {
      if (group.length < 2) continue;
      group.sort(_compareCandidates);
      final winner = group.last;
      for (final loser in group.take(group.length - 1)) {
        final habits = winners['habits']!;
        for (final entry in habits.entries.toList()) {
          if (entry.value.row['routineUuid'] == loser.uuid) {
            habits[entry.key] = _Candidate({
              ...entry.value.row,
              'routineUuid': winner.uuid,
              'routineId': null, // remapped to a local id on apply
            }, entry.value.deviceId);
          }
        }
        final scopes = winners['vacationScopes']!;
        for (final entry in scopes.entries.toList()) {
          if (entry.value.row['targetKind'] == 0 &&
              entry.value.row['targetUuid'] == loser.uuid) {
            scopes[entry.key] = _Candidate({
              ...entry.value.row,
              'targetUuid': winner.uuid,
            }, entry.value.deviceId);
          }
        }
        winners['routines']!.remove(loser.uuid);
        duplicatesMerged++;
      }
    }
  }

  // --- 5. Drop orphans (parent uuid did not survive). ---
  for (final table in kSyncChildTables) {
    final refs = kSyncParentRefs[table]!;
    winners[table]!.removeWhere((uuid, candidate) {
      for (final ref in refs.entries) {
        final parentUuid = candidate.row[ref.key] as String?;
        if (parentUuid == null ||
            !winners[ref.value]!.containsKey(parentUuid)) {
          orphansDropped++;
          return true;
        }
      }
      return false;
    });
  }

  // --- 5c. Habits are soft-linked to routines: an unknown/deleted routine
  // clears the link instead of dropping the habit. ---
  {
    final habits = winners['habits']!;
    final routineUuids = winners['routines']!.keys.toSet();
    for (final entry in habits.entries.toList()) {
      final routineUuid = entry.value.row['routineUuid'] as String?;
      if (routineUuid != null && !routineUuids.contains(routineUuid)) {
        habits[entry.key] = _Candidate({
          ...entry.value.row,
          'routineId': null,
          'routineUuid': null,
        }, entry.value.deviceId);
      }
    }
  }

  // --- 5c-ii. Habits are soft-linked to their stacking parent the same
  // way: a missing/deleted (or self) stackAfterHabitUuid clears the link
  // instead of dropping the habit. Only the uuid twin is cross-device;
  // the local stackAfterHabitId is remapped on apply. ---
  {
    final habits = winners['habits']!;
    final habitUuids = habits.keys.toSet();
    for (final entry in habits.entries.toList()) {
      final stackUuid = entry.value.row['stackAfterHabitUuid'] as String?;
      if (stackUuid != null &&
          (stackUuid == entry.key || !habitUuids.contains(stackUuid))) {
        habits[entry.key] = _Candidate({
          ...entry.value.row,
          'stackAfterHabitId': null,
          'stackAfterHabitUuid': null,
        }, entry.value.deviceId);
      }
    }
  }

  // --- 5d. Scope targets are polymorphic, so the generic parent map cannot
  // express them. A scope whose target is gone is dropped (it can never widen
  // a vacation); a period with no surviving scopes stays all-habits. ---
  {
    final targets = {
      0: winners['routines']!.keys.toSet(),
      1: winners['habits']!.keys.toSet(),
    };
    winners['vacationScopes']!.removeWhere((uuid, candidate) {
      final kind = candidate.row['targetKind'] as int?;
      final targetUuid = candidate.row['targetUuid'] as String?;
      final valid =
          kind != null &&
          targetUuid != null &&
          (targets[kind]?.contains(targetUuid) ?? false);
      if (!valid) orphansDropped++;
      return !valid;
    });
  }

  // --- 6. Natural-key dedupe: newest copy per logical key. ---
  void dedupe(String table, List<String> keyFields) {
    final byKey = <String, List<_Candidate>>{};
    for (final c in winners[table]!.values) {
      final key = keyFields.map((f) => '${c.row[f]}').join('|');
      (byKey[key] ??= []).add(c);
    }
    for (final group in byKey.values) {
      if (group.length < 2) continue;
      group.sort(_compareCandidates);
      for (final loser in group.take(group.length - 1)) {
        winners[table]!.remove(loser.uuid);
        duplicatesMerged++;
      }
    }
  }

  dedupe('checkins', ['habitUuid', 'date']);
  dedupe('freezes', ['habitUuid', 'date']);
  dedupe('skips', ['habitUuid', 'date']);
  dedupe('relapses', ['habitUuid', 'date']);
  dedupe('vacationScopes', ['periodUuid', 'targetKind', 'targetUuid']);

  // --- 7. Assemble the merged envelope. ---
  final data = <String, Object?>{
    for (final table in [...kSyncParentTables, ...kSyncChildTables])
      table: winners[table]!.values.map((c) => c.row).toList(),
    'tombstones': tombstones.values.toList(),
  };

  return SyncMergeResult(
    envelope: {
      'schemaVersion': 10,
      'exportedAt': now.toUtc().millisecondsSinceEpoch,
      'deviceId': deviceId,
      'data': data,
    },
    stats: SyncMergeStats(
      conflictsResolved: conflicts,
      deletedByTombstone: deletedByTombstone,
      orphansDropped: orphansDropped,
      duplicatesMerged: duplicatesMerged,
    ),
  );
}

List<Map<String, Object?>> _rows(Map<String, Object?> envelope, String table) {
  final data = envelope['data'];
  if (data is! Map<String, Object?>) return const [];
  final rows = data[table];
  if (rows is! List) return const [];
  // Normalize to the full current-schema key set so older envelopes (missing
  // nullable columns) merge and compare identically to current ones.
  return rows
      .whereType<Map<String, Object?>>()
      .map((r) => normalizeSyncRow(table, r))
      .toList();
}

String _deviceId(Map<String, Object?> envelope) =>
    envelope['deviceId'] as String? ?? '';

String _deviceIdOf(Map<String, Object?> tombstone) =>
    tombstone['deviceId'] as String? ?? '';

/// Orders candidates worst → best: updatedAt, then a symmetric content hash.
///
/// The tiebreak deliberately does NOT use the source deviceId: at equal
/// timestamps two devices hold the same uuid with different content, and a
/// deviceId tiebreak would make each device prefer its own copy — they would
/// swap winners every cycle and never converge. A content-only tiebreak gives
/// every device the same winner, so the state is a fixed point. The local
/// `id` is device-private and excluded (it differs across devices for the
/// same logical row and must not sway the outcome).
int _compareCandidates(_Candidate a, _Candidate b) {
  final byTime = a.updatedAt.compareTo(b.updatedAt);
  if (byTime != 0) return byTime;
  return _contentKey(a.row).compareTo(_contentKey(b.row));
}

/// Canonical content key: sorted-key JSON with the device-private `id`
/// removed. Matches the sync coordinator's change-detection comparison so a
/// merged result that equals the local state is never re-applied.
String _contentKey(Map<String, Object?> row) {
  final copy = Map<String, Object?>.from(row)..remove('id');
  return _canonical(copy);
}

int _compareTombstones(
  Map<String, Object?> a,
  Map<String, Object?> b,
  String deviceA,
  String deviceB,
) {
  final byTime = ((a['deletedAt'] as int?) ?? 0).compareTo(
    (b['deletedAt'] as int?) ?? 0,
  );
  if (byTime != 0) return byTime;
  return deviceA.compareTo(deviceB);
}

/// Canonical JSON with sorted keys — a stable tiebreak independent of map
/// insertion order.
String _canonical(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((k) => '$k').toList()..sort();
    return '{${keys.map((k) => '${jsonEncode(k)}:${_canonical(value[k])}').join(',')}}';
  }
  if (value is List) {
    return '[${value.map(_canonical).join(',')}]';
  }
  return jsonEncode(value);
}
