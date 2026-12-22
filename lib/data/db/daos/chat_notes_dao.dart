import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../app_database.dart';
import '../tables.dart';

part 'chat_notes_dao.g.dart';

/// Data access for the personal chat thought stream.
@DriftAccessor(tables: [ChatNotes, Tombstones])
class ChatNotesDao extends DatabaseAccessor<AppDatabase>
    with _$ChatNotesDaoMixin {
  ChatNotesDao(super.db);

  /// Newest first, so the stream reads like a conversation.
  ///
  /// [limit] bounds how much history is mounted at once; the chat screen
  /// grows it as the user scrolls toward the oldest note.
  Stream<List<ChatNote>> watchAll({int? limit}) {
    final query = select(chatNotes)
      ..orderBy([
        (n) => OrderingTerm(expression: n.createdAt, mode: OrderingMode.desc),
        // Ties on the timestamp (notes sent in the same millisecond) need a
        // stable order, or a LIMITed page can skip or repeat rows.
        (n) => OrderingTerm(expression: n.id, mode: OrderingMode.desc),
      ]);
    if (limit != null) query.limit(limit);
    return query.watch();
  }

  Future<List<ChatNote>> getAll() => select(chatNotes).get();

  Future<ChatNote?> getNote(int id) {
    return (select(chatNotes)..where((n) => n.id.equals(id))).getSingleOrNull();
  }

  Future<int> insertNote(ChatNotesCompanion entry) =>
      into(chatNotes).insert(entry);

  /// Edits stamp `updatedAt` so LWW sync sees the new content.
  Future<bool> updateNote(ChatNote entry) =>
      update(chatNotes)
          .replace(entry.copyWith(updatedAt: DateTime.now().toUtc()));

  /// Repoints restored voice memos at this device's audio directory.
  ///
  /// Every note whose stored [ChatNotes.audioPath] basename is in
  /// [restoredNames] gets `directory/<basename>`; notes whose audio was not
  /// restored keep their path (playback shows the existing unavailable state).
  /// The path is device-local, so `updatedAt` is deliberately left untouched:
  /// stamping it would push this device's path to every peer on the next sync.
  Future<int> remapAudioPaths({
    required String directory,
    required Set<String> restoredNames,
  }) async {
    if (restoredNames.isEmpty) return 0;
    final notes = await (select(
      chatNotes,
    )..where((n) => n.audioPath.isNotNull())).get();
    var updated = 0;
    for (final note in notes) {
      final path = note.audioPath;
      if (path == null) continue;
      final name = p.basename(path);
      if (!restoredNames.contains(name)) continue;
      final remapped = p.join(directory, name);
      if (remapped == path) continue;
      await (update(chatNotes)..where((n) => n.id.equals(note.id))).write(
        ChatNotesCompanion(audioPath: Value(remapped)),
      );
      updated++;
    }
    return updated;
  }

  /// Deletes the note and records its uuid for sync in the same transaction.
  Future<int> deleteNote(int id) async {
    return attachedDatabase.transaction(() async {
      final note = await getNote(id);
      if (note == null) return 0;
      await into(tombstones).insert(
        TombstonesCompanion.insert(
          uuid: note.uuid,
          sourceTable: 'chatNotes',
          deletedAt: DateTime.now().toUtc(),
          deviceId: attachedDatabase.deviceId,
        ),
        mode: InsertMode.insertOrReplace,
      );
      return (delete(chatNotes)..where((n) => n.id.equals(id))).go();
    });
  }
}
