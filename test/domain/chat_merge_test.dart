import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/schema_version.dart';
import 'package:nowpill/domain/sync_merge.dart';

/// Chat notes participate in the same deterministic LWW/tombstone merge as
/// every other parent table.
void main() {
  final now = DateTime.utc(2026, 11, 25, 12);

  Map<String, Object?> env(
    String device, {
    int schemaVersion = 7,
    List<Map<String, Object?>> notes = const [],
    List<Map<String, Object?>> tombstones = const [],
  }) {
    return {
      'schemaVersion': schemaVersion,
      'exportedAt': now.millisecondsSinceEpoch,
      'deviceId': device,
      'data': {'chatNotes': notes, 'tombstones': tombstones},
    };
  }

  Map<String, Object?> note(String uuid, int updatedAt, String body) => {
    'id': 1,
    'uuid': uuid,
    'updatedAt': updatedAt,
    'createdAt': 100,
    'body': body,
  };

  List<Map<String, Object?>> mergedNotes(SyncMergeResult result) {
    final data = result.envelope['data'] as Map<String, Object?>;
    return (data['chatNotes'] as List).cast<Map<String, Object?>>();
  }

  test('newer note copy wins regardless of envelope order', () {
    final older = env('a', notes: [note('n1', 100, 'old')]);
    final newer = env('b', notes: [note('n1', 200, 'new')]);
    for (final envelopes in [
      [older, newer],
      [newer, older],
    ]) {
      final result = mergeEnvelopes(
        envelopes: envelopes,
        deviceId: 'c',
        now: now,
      );
      final rows = mergedNotes(result);
      expect(rows, hasLength(1));
      expect(rows.single['body'], 'new');
      expect(result.envelope['schemaVersion'], kSchemaVersion);
    }
  });

  test('tombstone removes a note when the delete is at least as new', () {
    final result = mergeEnvelopes(
      envelopes: [
        env('a', notes: [note('n1', 100, 'gone')]),
        env(
          'b',
          tombstones: [
            {
              'uuid': 'n1',
              'sourceTable': 'chatNotes',
              'deletedAt': 150,
              'deviceId': 'b',
            },
          ],
        ),
      ],
      deviceId: 'c',
      now: now,
    );
    expect(mergedNotes(result), isEmpty);
    expect(result.stats.deletedByTombstone, 1);
  });

  test('chat reply fields survive an envelope merge', () {
    Map<String, Object?> reply(String uuid, int updatedAt) => {
      ...note(uuid, updatedAt, 'voice memo'),
      'parentUuid': 'parent-1',
      'audioPath': 'audio/n1.m4a',
      'transcript': 'buy milk',
    };

    final result = mergeEnvelopes(
      envelopes: [
        env('a', schemaVersion: 15, notes: [reply('n1', 100)]),
        env('b', schemaVersion: 15, notes: [reply('n1', 100)]),
      ],
      deviceId: 'c',
      now: now,
    );

    final rows = mergedNotes(result);
    expect(rows, hasLength(1));
    // The same note in two envelopes is one row, not a conflict.
    expect(result.stats.conflictsResolved, 0);
    expect(rows.single['parentUuid'], 'parent-1');
    expect(rows.single['audioPath'], 'audio/n1.m4a');
    expect(rows.single['transcript'], 'buy milk');
  });

  test('pre-v8 envelope without chatNotes merges as an empty table', () {
    final result = mergeEnvelopes(
      envelopes: [
        {'schemaVersion': 7, 'exportedAt': 0, 'deviceId': 'old', 'data': {}},
      ],
      deviceId: 'c',
      now: now,
    );
    expect(mergedNotes(result), isEmpty);
  });
}
