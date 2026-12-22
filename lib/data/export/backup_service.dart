import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../../core/l10n/service_strings.dart';
import '../../domain/date_utils.dart';
import '../export/export_service.dart';

/// Shares exported bytes through the platform share sheet.
///
/// Returns whether the share completed. Integration tests substitute this
/// instead of driving the real sheet, which no test can dismiss.
typedef BackupSharer = Future<bool> Function({
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
});

/// Outcome of an export attempt, for the Settings UI to report.
enum ExportOutcome {
  /// A file was saved (desktop) or the share sheet completed (mobile).
  shared,

  /// The user dismissed the save dialog / share sheet.
  cancelled,

  /// The platform could not complete the export.
  failed,
}

/// User-facing backup operations: export the database (with voice-memo audio)
/// to a zip file and restore from a zip or a plain JSON file. The pure
/// validate/restore steps delegate to [ExportService]; this layer adds zip
/// packing plus platform file I/O (save dialog on desktop, share sheet on
/// mobile).
class BackupService {
  BackupService(this._export, {BackupSharer? share, this._voiceDirectoryPath})
    : _share = share ?? _shareSheet;

  final ExportService _export;

  /// The mobile share step. Defaults to the real share sheet.
  final BackupSharer _share;

  /// Folder holding voice-memo audio files (`<documents>/voice` in the app),
  /// or null when the caller has none. Only audio inside this folder is packed
  /// into zips, and zip restores write audio back here.
  final String? _voiceDirectoryPath;

  /// Zip entry carrying the unchanged JSON envelope.
  static const String _envelopeEntry = 'backup.json';

  /// Zip entry prefix for audio files, e.g. `voice/<basename>.m4a`.
  static const String _voiceEntryPrefix = 'voice/';

  static Future<bool> _shareSheet({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
  }) async {
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, mimeType: mimeType, name: fileName)],
        fileNameOverrides: [fileName],
        subject: ServiceStrings.current.shareBackup,
      ),
    );
    return result.status == ShareResultStatus.success;
  }

  /// Suggested backup file name, e.g. `nowpill-backup-2026-11-23.zip`.
  String suggestFileName([DateTime? now]) {
    return 'nowpill-backup-${formatDate(now ?? DateTime.now())}.zip';
  }

  /// The full database as a pretty-printed JSON string.
  Future<String> exportToString() => _export.exportToString();

  /// The full backup as zip bytes: `backup.json` plus every voice-memo audio
  /// file the envelope references that still exists in the voice directory.
  Future<Uint8List> exportZipBytes() async {
    final envelope = await _export.collect();
    final json = const JsonEncoder.withIndent('  ').convert(envelope.toJson());
    final archive = Archive()
      ..addFile(ArchiveFile.string(_envelopeEntry, json));
    final voiceDir = _voiceDirectoryPath;
    if (voiceDir != null) {
      final names = <String>{};
      for (final note in envelope.chatNotes) {
        final path = note.audioPath;
        if (path == null || path.isEmpty) continue;
        final name = p.basename(path);
        // Only files directly inside the voice directory keep the relative
        // entry name the restore path relies on.
        if (!_isSafeVoiceName(name) ||
            !p.equals(p.dirname(p.normalize(path)), p.normalize(voiceDir))) {
          continue;
        }
        names.add(name);
      }
      for (final name in names.toList()..sort()) {
        final file = File(p.join(voiceDir, name));
        if (!file.existsSync()) continue; // The memo's audio is gone.
        archive.addFile(
          ArchiveFile.bytes(
            '$_voiceEntryPrefix$name',
            await file.readAsBytes(),
          ),
        );
      }
    }
    return ZipEncoder().encodeBytes(archive);
  }

  /// Validates a candidate backup without touching the database. Returns the
  /// parsed envelope so the UI can show a replace-all confirmation summary.
  /// Throws [ImportFormatException] when the payload is invalid.
  ExportEnvelope validate(String json) => _export.parseEnvelope(json);

  /// Validates a picked `.json` or `.zip` backup without touching the database
  /// or the voice directory. Throws [ImportFormatException] when invalid.
  ExportEnvelope validateBytes(String fileName, Uint8List bytes) {
    if (!_isZip(fileName)) return validate(_decodeJson(bytes));
    return validate(_unpackZip(bytes).json);
  }

  /// Replaces all data with [json] in a single transaction. Returns the
  /// imported envelope. Throws [ImportFormatException] on invalid payloads
  /// (the database is left untouched on any failure).
  Future<ExportEnvelope> restore(String json) => _export.importFromString(json);

  /// Restores a picked backup from raw bytes.
  ///
  /// A `.json` file goes straight through [restore]. A `.zip` carries
  /// `backup.json` plus optional `voice/<file>` audio entries: every entry is
  /// sanitized, audio is written into the voice directory, the envelope is
  /// imported in one transaction, and restored notes are repointed at the
  /// current voice directory. Throws [ImportFormatException] for an
  /// unreadable archive, a missing or malformed envelope, or an unsafe entry.
  Future<ExportEnvelope> restoreBytes(String fileName, Uint8List bytes) async {
    if (!_isZip(fileName)) return restore(_decodeJson(bytes));
    final unpacked = _unpackZip(bytes);
    // Parse before writing anything: a malformed envelope must leave both the
    // database and the voice directory untouched.
    validate(unpacked.json);
    final voiceDir = _voiceDirectoryPath;
    if (voiceDir != null && unpacked.audio.isNotEmpty) {
      Directory(voiceDir).createSync(recursive: true);
      for (final entry in unpacked.audio) {
        File(p.join(voiceDir, entry.name)).writeAsBytesSync(entry.bytes);
      }
    }
    final envelope = await restore(unpacked.json);
    if (voiceDir != null && unpacked.audio.isNotEmpty) {
      // The envelope keeps the old absolute paths (it is a portable payload),
      // but playback on this device needs this install's container path.
      await _export.remapRestoredAudioPaths(
        directory: voiceDir,
        restoredNames: {for (final entry in unpacked.audio) entry.name},
      );
    }
    return envelope;
  }

  bool _isZip(String fileName) => fileName.toLowerCase().endsWith('.zip');

  String _decodeJson(Uint8List bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException catch (e) {
      throw ImportFormatException('Invalid backup bytes: $e');
    }
  }

  /// Reads `backup.json` and the audio entries out of a zip, rejecting any
  /// entry that is not the envelope or a safe `voice/<basename>` path.
  ({String json, List<({String name, Uint8List bytes})> audio}) _unpackZip(
    Uint8List bytes,
  ) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw ImportFormatException('Not a valid zip archive.');
    }
    String? json;
    final audio = <({String name, Uint8List bytes})>[];
    try {
      for (final entry in archive) {
        if (!entry.isFile) continue;
        final name = p.posix.normalize(entry.name);
        if (name == _envelopeEntry) {
          json = utf8.decode(entry.readBytes() ?? const []);
          continue;
        }
        final base = name.startsWith(_voiceEntryPrefix)
            ? name.substring(_voiceEntryPrefix.length)
            : null;
        if (base == null || !_isSafeVoiceName(base)) {
          throw ImportFormatException('Unsafe zip entry: ${entry.name}');
        }
        audio.add((name: base, bytes: entry.readBytes() ?? Uint8List(0)));
      }
    } on ImportFormatException {
      rethrow;
    } catch (e) {
      throw ImportFormatException('Failed to read zip: $e');
    }
    if (json == null) {
      throw ImportFormatException('The zip has no $_envelopeEntry.');
    }
    return (json: json, audio: audio);
  }

  /// Whether [name] is a single path segment that can be joined under the
  /// voice directory without escaping it.
  bool _isSafeVoiceName(String name) {
    if (name.isEmpty || name == '.' || name == '..') return false;
    if (name.contains('/') || name.contains(r'\')) return false;
    return p.posix.basename(name) == name;
  }

  /// Exports to a file. Mobile opens the share sheet; desktop opens a save
  /// dialog. Returns the outcome for the UI.
  Future<ExportOutcome> exportToFile() async {
    final Uint8List bytes;
    try {
      bytes = await exportZipBytes();
    } catch (_) {
      return ExportOutcome.failed;
    }
    final fileName = suggestFileName();

    try {
      if (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS) {
        final shared = await _share(
          bytes: bytes,
          fileName: fileName,
          mimeType: 'application/zip',
        );
        return shared ? ExportOutcome.shared : ExportOutcome.cancelled;
      }
      // Native platforms: save dialog.
      final uri = await FilePicker.saveFile(
        dialogTitle: ServiceStrings.current.saveBackup,
        fileName: fileName,
        bytes: bytes,
        mimeType: 'application/zip',
      );
      return uri == null ? ExportOutcome.cancelled : ExportOutcome.shared;
    } catch (_) {
      return ExportOutcome.failed;
    }
  }

  /// Suggested CSV export file name, e.g. `nowpill-export-2026-11-23.csv`.
  String suggestCsvFileName([DateTime? now]) {
    return 'nowpill-export-${formatDate(now ?? DateTime.now())}.csv';
  }

  /// Exports the long-format CSV (see `ExportService.toCsvString`) through
  /// the same save/share/download paths as the JSON backup.
  Future<ExportOutcome> exportCsvToFile() async {
    final String csv;
    try {
      csv = await _export.toCsvString();
    } catch (_) {
      return ExportOutcome.failed;
    }
    final bytes = Uint8List.fromList(utf8.encode(csv));
    final fileName = suggestCsvFileName();
    try {
      if (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS) {
        final shared = await _share(
          bytes: bytes,
          fileName: fileName,
          mimeType: 'text/csv',
        );
        return shared ? ExportOutcome.shared : ExportOutcome.cancelled;
      }
      final uri = await FilePicker.saveFile(
        dialogTitle: ServiceStrings.current.saveBackup,
        fileName: fileName,
        bytes: bytes,
        mimeType: 'text/csv',
      );
      return uri == null ? ExportOutcome.cancelled : ExportOutcome.shared;
    } catch (_) {
      return ExportOutcome.failed;
    }
  }

  /// Opens a file picker restricted to CSV and reads it as a string.
  Future<String?> pickCsvFile() async {
    final file = await FilePicker.pickFile(
      dialogTitle: ServiceStrings.current.pickBackup,
      type: FileType.custom,
      allowedExtensions: const ['csv'],
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    return utf8.decode(bytes);
  }

  /// Opens a file picker and reads the selected backup (`.json` or `.zip`).
  /// Returns null if the user cancels. Throws on read failure.
  Future<({String name, Uint8List bytes})?> pickBackupFile() async {
    final file = await FilePicker.pickFile(
      dialogTitle: ServiceStrings.current.pickBackup,
      type: FileType.custom,
      allowedExtensions: const ['json', 'zip'],
    );
    if (file == null) return null;
    return (name: file.name, bytes: await file.readAsBytes());
  }
}
