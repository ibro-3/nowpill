import 'package:drift/drift.dart';

import '../db/app_database.dart';
import '../db/daos/chat_notes_dao.dart';
import 'undo_delete.dart';

/// Maximum length of a note, after trimming.
const int kMaxChatNoteLength = 4000;

/// Thrown when a note body is empty or too long.
class InvalidChatNoteException implements Exception {
  const InvalidChatNoteException(this.message);
  final String message;
  @override
  String toString() => 'InvalidChatNoteException: $message';
}

/// Validates and normalizes note text before it reaches the database.
String normalizeChatNoteBody(String body) {
  final trimmed = body.trim();
  if (trimmed.isEmpty) {
    throw const InvalidChatNoteException('A note cannot be empty.');
  }
  if (trimmed.length > kMaxChatNoteLength) {
    throw const InvalidChatNoteException(
      'A note cannot exceed $kMaxChatNoteLength characters.',
    );
  }
  return trimmed;
}

/// Repository for the local-only personal chat stream.
class ChatRepository {
  ChatRepository(this._db);

  final AppDatabase _db;

  ChatNotesDao get _notes => _db.chatNotesDao;

  Stream<List<ChatNote>> watchAll({int? limit}) =>
      _notes.watchAll(limit: limit);

  Future<List<ChatNote>> getAll() => _notes.getAll();

  /// Creates a note. A voice memo ([audioPath] set) may have an empty body;
  /// every other note must have non-empty text. Both the body of a memo and
  /// the transcript are trimmed and capped at [kMaxChatNoteLength], so a long
  /// transcript can always be sent.
  Future<int> create(
    String body, {
    String? parentUuid,
    String? audioPath,
    String? transcript,
  }) {
    final normalizedBody = audioPath != null
        ? _normalizeTranscript(body) ?? ''
        : normalizeChatNoteBody(body);
    return _notes.insertNote(
      ChatNotesCompanion.insert(
        body: normalizedBody,
        createdAt: DateTime.now().toUtc(),
        parentUuid: Value(parentUuid),
        audioPath: Value(audioPath),
        transcript: Value(_normalizeTranscript(transcript)),
      ),
    );
  }

  /// Trims the transcript, drops an empty one, and caps it at the note limit.
  String? _normalizeTranscript(String? transcript) {
    final trimmed = transcript?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed.length > kMaxChatNoteLength
        ? trimmed.substring(0, kMaxChatNoteLength)
        : trimmed;
  }

  Future<bool> edit(int id, String body) async {
    final note = await _notes.getNote(id);
    if (note == null) return false;
    return _notes.updateNote(note.copyWith(body: normalizeChatNoteBody(body)));
  }

  Future<int> delete(int id) => _notes.deleteNote(id);

  /// Deletes a note and returns a snapshot for an Undo snackbar.
  Future<NoteUndoSnapshot?> deleteWithUndo(int id) async {
    final note = await _notes.getNote(id);
    if (note == null) return null;
    await delete(id);
    return NoteUndoSnapshot(note);
  }
}
