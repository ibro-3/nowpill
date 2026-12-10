import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/export/export_service.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/domain/sync_merge.dart';

/// Database-level sync merge cases: the pure engine is covered in
/// test/domain/sync_merge_test.dart, this file proves the merged envelope
/// applies to a real database and converges (LWW tie, tombstone vs edit,
/// idempotent re-apply).
void main() {
  // Each test opens two databases (two simulated devices), each with its own
  // in-memory executor.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  final now = DateTime.utc(2026, 11, 23, 12);

  late AppDatabase dbA;
  late AppDatabase dbB;
  late HabitRepository habitsA;
  late HabitRepository habitsB;

  setUp(() {
    dbA = AppDatabase.withExecutor(NativeDatabase.memory(), deviceId: 'devA');
    dbB = AppDatabase.withExecutor(NativeDatabase.memory(), deviceId: 'devB');
    habitsA = HabitRepository(dbA);
    habitsB = HabitRepository(dbB);
  });

  tearDown(() async {
    await dbA.close();
    await dbB.close();
  });

  Future<Map<String, Object?>> envelopeOf(AppDatabase db) async {
    final json = await ExportService(db).exportToString();
    return jsonDecode(json) as Map<String, Object?>;
  }

  Map<String, Object?> dataOf(Map<String, Object?> envelope) =>
      envelope['data']! as Map<String, Object?>;

  List<Map<String, Object?>> rowsOf(
    Map<String, Object?> envelope,
    String table,
  ) => (dataOf(envelope)[table]! as List).cast<Map<String, Object?>>();

  /// Creates a habit on A and merges it into B, so both devices hold the same
  /// logical row (same uuid, different local ids).
  Future<void> shareHabitFromAToB(String name) async {
    await habitsA.create(name: name, color: 1);
    await ExportService(dbB).applyMerged(
      mergeEnvelopes(
        envelopes: [await envelopeOf(dbA)],
        deviceId: 'devB',
        now: now,
      ).envelope,
    );
  }

  test('LWW tie picks the same winner on every device', () async {
    await shareHabitFromAToB('Read');

    final envA = await envelopeOf(dbA);
    final envB = await envelopeOf(dbB);
    for (final (env, name) in [(envA, 'A copy'), (envB, 'B copy')]) {
      final row = rowsOf(env, 'habits').single;
      row['name'] = name;
      row['updatedAt'] = 5000; // identical timestamps: the tie case
    }

    final mergedOnA = mergeEnvelopes(
      envelopes: [envA, envB],
      deviceId: 'devA',
      now: now,
    );
    final mergedOnB = mergeEnvelopes(
      envelopes: [envB, envA], // reversed input order must not matter
      deviceId: 'devB',
      now: now,
    );

    final winner = rowsOf(mergedOnA.envelope, 'habits').single['name'];
    expect(rowsOf(mergedOnB.envelope, 'habits').single['name'], winner);
    expect(mergedOnA.stats.conflictsResolved, 1);

    await ExportService(dbA).applyMerged(mergedOnA.envelope);
    await ExportService(dbB).applyMerged(mergedOnB.envelope);
    expect((await habitsA.getAll()).single.name, winner);
    expect((await habitsB.getAll()).single.name, winner);
  });

  test('an edit newer than the tombstone resurrects the habit', () async {
    await shareHabitFromAToB('Read');
    final idA = (await habitsA.getAll()).single.id;
    final idB = (await habitsB.getAll()).single.id;
    await habitsB.update(
      (await habitsB.getById(idB))!.copyWith(name: 'Read books'),
    );
    await habitsA.delete(idA);

    final envA = await envelopeOf(dbA);
    final envB = await envelopeOf(dbB);
    final deletedAt = rowsOf(envA, 'tombstones').single['deletedAt']! as int;
    rowsOf(envB, 'habits').single['updatedAt'] = deletedAt + 1000;

    final mergedA = mergeEnvelopes(
      envelopes: [envA, envB],
      deviceId: 'devA',
      now: now,
    );
    expect(rowsOf(mergedA.envelope, 'habits').single['name'], 'Read books');
    expect(mergedA.stats.deletedByTombstone, 0);

    await ExportService(dbA).applyMerged(mergedA.envelope);
    await ExportService(dbB).applyMerged(
      mergeEnvelopes(
        envelopes: [envB, envA],
        deviceId: 'devB',
        now: now,
      ).envelope,
    );
    expect((await habitsA.getAll()).single.name, 'Read books');
    expect((await habitsB.getAll()).single.name, 'Read books');
  });

  test('a tombstone newer than the edit keeps the habit deleted', () async {
    await shareHabitFromAToB('Read');
    final idA = (await habitsA.getAll()).single.id;
    final idB = (await habitsB.getAll()).single.id;
    await habitsB.update(
      (await habitsB.getById(idB))!.copyWith(name: 'Read books'),
    );
    await habitsA.delete(idA);

    final envA = await envelopeOf(dbA);
    final envB = await envelopeOf(dbB);
    final editedAt = rowsOf(envB, 'habits').single['updatedAt']! as int;
    rowsOf(envA, 'tombstones').single['deletedAt'] = editedAt + 1000;

    final mergedA = mergeEnvelopes(
      envelopes: [envA, envB],
      deviceId: 'devA',
      now: now,
    );
    expect(rowsOf(mergedA.envelope, 'habits'), isEmpty);
    expect(mergedA.stats.deletedByTombstone, 1);

    await ExportService(dbA).applyMerged(mergedA.envelope);
    await ExportService(dbB).applyMerged(
      mergeEnvelopes(
        envelopes: [envB, envA],
        deviceId: 'devB',
        now: now,
      ).envelope,
    );
    expect(await habitsA.getAll(), isEmpty);
    expect(await habitsB.getAll(), isEmpty);
  });

  test('re-applying the same merged envelope is idempotent', () async {
    await shareHabitFromAToB('Read');
    final idB = (await habitsB.getAll()).single.id;
    await habitsB.checkIn(idB, '2026-11-20');

    final merged = mergeEnvelopes(
      envelopes: [await envelopeOf(dbA), await envelopeOf(dbB)],
      deviceId: 'devB',
      now: now,
    );

    await ExportService(dbB).applyMerged(merged.envelope);
    final first = await envelopeOf(dbB);
    await ExportService(dbB).applyMerged(merged.envelope);
    final second = await envelopeOf(dbB);

    expect(
      jsonEncode(_sorted(dataOf(second))),
      jsonEncode(_sorted(dataOf(first))),
      reason: 'a second apply must be a no-op',
    );
    expect(await dbB.select(dbB.habitCheckins).get(), hasLength(1));
    expect(await habitsB.getAll(), hasLength(1));
  });
}

Object? _sorted(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((k) => '$k').toList()..sort();
    return {for (final key in keys) key: _sorted(value[key])};
  }
  if (value is List) return value.map(_sorted).toList();
  return value;
}
