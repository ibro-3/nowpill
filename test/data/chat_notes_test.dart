import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/export/export_service.dart';
import 'package:nowpill/data/repositories/chat_repository.dart';
import 'package:nowpill/domain/schema_version.dart';
import 'package:sqlite3/sqlite3.dart';

import 'test_database.dart';

/// Schema v8: the personal chat table, repository rules, tombstones and
/// export/import compatibility with older envelopes.
void main() {
  group('migration → v9', () {
    test('adds chat_notes and drops the removed task tables', () async {
      final raw = sqlite3.openInMemory();
      raw.execute('PRAGMA user_version = 7');
      raw.execute('''
        CREATE TABLE tasks (
          id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
          uuid TEXT NOT NULL DEFAULT '', updated_at INTEGER NOT NULL DEFAULT 0,
          title TEXT NOT NULL, notes TEXT,
          due_at INTEGER, priority INTEGER NOT NULL DEFAULT 0,
          completed_at INTEGER, recurrence_rule TEXT, reminder_at INTEGER,
          created_at INTEGER NOT NULL, sort_order INTEGER NOT NULL DEFAULT 0,
          list_id INTEGER, list_uuid TEXT
        )
      ''');
      raw.execute(
        "INSERT INTO tasks (id, title, created_at) VALUES (1, 'Keep me', 1000)",
      );

      final db = AppDatabase.withExecutor(
        NativeDatabase.opened(raw, closeUnderlyingOnClose: true),
      );
      final version = await db
          .customSelect('PRAGMA user_version')
          .map((r) => r.data.values.first as int)
          .getSingle();
      expect(version, kSchemaVersion);
      expect(await db.select(db.chatNotes).get(), isEmpty);
      final surviving = await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'tasks'",
          )
          .get();
      expect(surviving, isEmpty);
      await db.close();
    });
  });

  group('migration → v14', () {
    test('adds parent_uuid and keeps notes', () async {
      final raw = sqlite3.openInMemory();
      raw.execute('PRAGMA user_version = 13');
      raw.execute('''
        CREATE TABLE chat_notes (
          id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
          uuid TEXT NOT NULL,
          updated_at INTEGER NOT NULL,
          created_at INTEGER NOT NULL,
          body TEXT NOT NULL
        )
      ''');
      raw.execute('''
        INSERT INTO chat_notes (uuid, updated_at, created_at, body)
        VALUES ('note-uuid', 10000, 10000, 'kept note')
      ''');

      final db = AppDatabase.withExecutor(
        NativeDatabase.opened(raw, closeUnderlyingOnClose: true),
      );
      final version = await db
          .customSelect('PRAGMA user_version')
          .map((r) => r.data.values.first as int)
          .getSingle();
      expect(version, kSchemaVersion);
      final note = (await db.select(db.chatNotes).get()).single;
      expect(note.body, 'kept note');
      expect(note.parentUuid, isNull);
      await db.close();
    });
  });

  group('migration from v14', () {
    test('adds audio_path and transcript and keeps notes', () async {
      final raw = sqlite3.openInMemory();
      raw.execute('PRAGMA user_version = 14');
      raw.execute('''
        CREATE TABLE chat_notes (
          id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
          uuid TEXT NOT NULL,
          updated_at INTEGER NOT NULL,
          created_at INTEGER NOT NULL,
          body TEXT NOT NULL,
          parent_uuid TEXT
        )
      ''');
      raw.execute('''
        INSERT INTO chat_notes (uuid, updated_at, created_at, body, parent_uuid)
        VALUES ('note-uuid', 10000, 10000, 'kept note', NULL)
      ''');

      final db = AppDatabase.withExecutor(
        NativeDatabase.opened(raw, closeUnderlyingOnClose: true),
      );
      final version = await db
          .customSelect('PRAGMA user_version')
          .map((r) => r.data.values.first as int)
          .getSingle();
      expect(version, kSchemaVersion);
      final note = (await db.select(db.chatNotes).get()).single;
      expect(note.body, 'kept note');
      expect(note.audioPath, isNull);
      expect(note.transcript, isNull);
      await db.close();
    });
  });

  group('chat repository', () {
    late AppDatabase db;
    late ChatRepository repo;

    setUp(() {
      db = createTestDatabase();
      repo = ChatRepository(db);
    });
    tearDown(() => db.close());

    test('creates trimmed notes, edits them, and tombstones deletes', () async {
      final id = await repo.create('  hello self  ');
      final note = (await repo.getAll()).single;
      expect(note.id, id);
      expect(note.body, 'hello self');
      expect(
        note.updatedAt.millisecondsSinceEpoch,
        greaterThanOrEqualTo(note.createdAt.millisecondsSinceEpoch),
      );

      expect(await repo.edit(id, '  edited  '), isTrue);
      final edited = (await repo.getAll()).single;
      expect(edited.body, 'edited');
      expect(
        edited.updatedAt.millisecondsSinceEpoch,
        greaterThanOrEqualTo(note.updatedAt.millisecondsSinceEpoch),
      );

      expect(await repo.delete(id), 1);
      expect(await repo.getAll(), isEmpty);
      final tombstones = await db.select(db.tombstones).get();
      expect(tombstones.single.uuid, edited.uuid);
      expect(tombstones.single.sourceTable, 'chatNotes');
    });

    test('rejects empty and overlong bodies', () async {
      expect(
        () => repo.create('   '),
        throwsA(isA<InvalidChatNoteException>()),
      );
      expect(
        () => repo.create('x' * (kMaxChatNoteLength + 1)),
        throwsA(isA<InvalidChatNoteException>()),
      );
      expect(await repo.getAll(), isEmpty);
    });

    test('voice memos may have an empty body', () async {
      final id = await repo.create(
        '   ',
        audioPath: '/tmp/voice/a.m4a',
        transcript: '  hello there  ',
      );
      final note = (await repo.getAll()).single;
      expect(note.id, id);
      expect(note.body, isEmpty);
      expect(note.audioPath, '/tmp/voice/a.m4a');
      expect(note.transcript, 'hello there');
    });

    test('an empty body is still rejected without audio', () async {
      expect(
        () => repo.create('', transcript: 'orphan transcript'),
        throwsA(isA<InvalidChatNoteException>()),
      );
      expect(await repo.getAll(), isEmpty);
    });

    test('transcript is capped at kMaxChatNoteLength', () async {
      await repo.create(
        '',
        audioPath: '/tmp/voice/long.m4a',
        transcript: 'x' * (kMaxChatNoteLength + 50),
      );
      final note = (await repo.getAll()).single;
      expect(note.transcript, hasLength(kMaxChatNoteLength));
    });

    test('a memo body is capped instead of rejected', () async {
      // The UI passes the transcript as the body; a long memo must still save.
      final long = 'x' * (kMaxChatNoteLength + 50);
      await repo.create(
        long,
        audioPath: '/tmp/voice/long.m4a',
        transcript: long,
      );
      final note = (await repo.getAll()).single;
      expect(note.body, hasLength(kMaxChatNoteLength));
      expect(note.transcript, hasLength(kMaxChatNoteLength));
    });
  });

  group('export / import', () {
    test('v8 round-trip preserves notes', () async {
      final db = createTestDatabase();
      final repo = ChatRepository(db);
      await repo.create('first thought');
      await repo.create('second thought');
      final json = await ExportService(db).exportToString();
      await db.close();

      final restored = createTestDatabase();
      await ExportService(restored).importFromString(json);
      final bodies =
          (await restored.select(restored.chatNotes).get())
              .map((n) => n.body)
              .toList()
            ..sort();
      expect(bodies, ['first thought', 'second thought']);
      await restored.close();
    });

    test('replies round-trip through export/import', () async {
      final db = createTestDatabase();
      final repo = ChatRepository(db);
      final parentId = await repo.create('parent note');
      final parent = (await repo.getAll()).singleWhere((n) => n.id == parentId);
      await repo.create('reply note', parentUuid: parent.uuid);
      final json = await ExportService(db).exportToString();
      await db.close();

      final decoded = jsonDecode(json) as Map<String, Object?>;
      final data = decoded['data'] as Map<String, Object?>;
      final childJson = (data['chatNotes'] as List<Object?>)
          .cast<Map<String, Object?>>()
          .singleWhere((n) => n['body'] == 'reply note');
      expect(childJson['parentUuid'], parent.uuid);

      final restored = createTestDatabase();
      await ExportService(restored).importFromString(json);
      final notes = await restored.select(restored.chatNotes).get();
      final restoredParent = notes.singleWhere((n) => n.body == 'parent note');
      final restoredChild = notes.singleWhere((n) => n.body == 'reply note');
      expect(restoredChild.parentUuid, restoredParent.uuid);
      await restored.close();
    });

    test('voice memo fields round-trip through export/import', () async {
      final db = createTestDatabase();
      final repo = ChatRepository(db);
      await repo.create('', audioPath: '/tmp/voice/a.m4a', transcript: 'hello');
      final json = await ExportService(db).exportToString();
      await db.close();

      final restored = createTestDatabase();
      await ExportService(restored).importFromString(json);
      final note = (await restored.select(restored.chatNotes).get()).single;
      expect(note.body, isEmpty);
      expect(note.audioPath, '/tmp/voice/a.m4a');
      expect(note.transcript, 'hello');
      await restored.close();
    });

    test('v7 payload without chatNotes imports as an empty stream', () async {
      final payload = {
        'schemaVersion': 7,
        'exportedAt': DateTime.utc(2026, 11, 25).millisecondsSinceEpoch,
        'deviceId': 'old',
        'data': {
          'tasks': <Object>[],
          'subtasks': <Object>[],
          'taskLists': <Object>[],
          'tags': <Object>[],
          'taskTags': <Object>[],
          'habits': <Object>[],
          'checkins': <Object>[],
          'relapses': <Object>[],
          'vacations': <Object>[],
          'routines': <Object>[],
          'vacationScopes': <Object>[],
          'freezes': <Object>[],
          'tombstones': <Object>[],
        },
      };
      final db = createTestDatabase();
      final envelope = await ExportService(db)
          .importFromString(jsonEncode(payload));
      expect(envelope.schemaVersion, kExportSchemaVersion);
      expect(envelope.chatNotes, isEmpty);
      await db.close();
    });
  });

  group('bounded history', () {
    test('watchAll(limit) streams only the newest notes', () async {
      final db = createTestDatabase();
      addTearDown(db.close);
      final repo = ChatRepository(db);
      for (var i = 0; i < 60; i++) {
        await repo.create('note $i');
      }
      final page = await repo.watchAll(limit: 10).first;
      expect(page, hasLength(10));
      expect(page.map((n) => n.body).toSet(), {
        for (var i = 50; i < 60; i++) 'note $i',
      });
    });
  });
}
