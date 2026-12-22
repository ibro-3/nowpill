import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../domain/date_utils.dart';
import '../export/backup_service.dart';

/// Rotating daily local backups — a safety net that needs no user action.
///
/// On the first app launch of a day the coordinator writes a zip snapshot
/// (the JSON envelope plus voice-memo audio) to
/// `<documents>/nowpill-backups/nowpill-auto-YYYY-MM-DD.zip` and prunes older
/// files beyond [keep]. Plain-JSON snapshots from older builds stay listed and
/// restorable. Restoring is always explicit (Settings list → confirm →
/// replace-all); nothing is ever restored automatically.
class AutoBackupService {
  AutoBackupService({
    required this._backup,
    required this._directoryPath,
    this.keep = 7,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final BackupService _backup;
  final String _directoryPath;
  final DateTime Function() _clock;

  /// How many daily snapshots to keep.
  final int keep;

  static const String prefix = 'nowpill-auto-';

  /// Current snapshot extension (zip carrying the envelope + audio).
  static const String suffix = '.zip';

  /// Snapshots written before zips were introduced are plain JSON envelopes.
  static const String legacySuffix = '.json';

  Directory get directory => Directory(_directoryPath);

  String fileNameFor(DateTime day) => '$prefix${_dayKey(day)}$suffix';

  String _dayKey(DateTime d) => formatDate(d);

  /// Writes today's snapshot if it does not exist yet, then prunes. Returns
  /// the file written, or null when today's backup already existed. Never
  /// throws — a failing backup must not affect the app.
  Future<File?> runDailyBackup() => _writeSnapshot(force: false);

  /// Writes today's snapshot unconditionally (the Settings "Back up now"
  /// action), then prunes. Returns null on failure.
  Future<File?> runNow() => _writeSnapshot(force: true);

  Future<File?> _writeSnapshot({required bool force}) async {
    try {
      final dir = directory;
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final target = File(p.join(dir.path, fileNameFor(_clock())));
      if (!force && target.existsSync()) return null;
      final bytes = await _backup.exportZipBytes();
      // Write-then-rename: a crash mid-write never leaves a partial snapshot
      // that a later launch would treat as today's finished backup.
      final temp = File('${target.path}.tmp');
      temp.writeAsBytesSync(bytes, flush: true);
      temp.renameSync(target.path);
      prune();
      return target;
    } catch (_) {
      return null;
    }
  }

  /// A read-only overview for the Settings health card: the newest snapshot,
  /// how many exist and how much space they take. Never throws.
  Future<AutoBackupSummary> summary() async {
    try {
      final files = listBackups();
      if (files.isEmpty) return const AutoBackupSummary();
      var bytes = 0;
      for (final file in files) {
        try {
          bytes += file.lengthSync();
        } catch (_) {
          // A file removed mid-scan just contributes nothing.
        }
      }
      return AutoBackupSummary(
        latest: files.last,
        count: files.length,
        totalBytes: bytes,
      );
    } catch (_) {
      return const AutoBackupSummary();
    }
  }

  /// Deletes the oldest snapshots beyond [keep]. Returns files removed.
  List<File> prune() {
    final files = listBackups();
    if (files.length <= keep) return const [];
    // Names are date-keyed, so lexical order == chronological order.
    final excess = files.sublist(0, files.length - keep);
    final removed = <File>[];
    for (final f in excess) {
      try {
        f.deleteSync();
        removed.add(f);
      } catch (_) {
        // Leave undeletable files; next run retries.
      }
    }
    return removed;
  }

  /// Existing snapshots (`.zip` and legacy `.json`), oldest first.
  List<File> listBackups() {
    final dir = directory;
    if (!dir.existsSync()) return const [];
    final files =
        dir.listSync().whereType<File>().where((f) {
            final name = p.basename(f.path);
            return name.startsWith(prefix) &&
                (name.endsWith(suffix) || name.endsWith(legacySuffix));
          }).toList()
          ..sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
    return files;
  }

  /// Reads a snapshot for the restore flow. Returns its raw bytes (zip or
  /// legacy JSON); [BackupService.restoreBytes] decides by file name. Throws
  /// on unreadable files (the caller reports the failure).
  Uint8List readBackup(File file) => file.readAsBytesSync();
}

/// Read-only view of the rotating backups for the Settings health card.
class AutoBackupSummary {
  const AutoBackupSummary({this.latest, this.count = 0, this.totalBytes = 0});

  /// The newest snapshot, or null when none exist.
  final File? latest;

  /// How many snapshots are kept.
  final int count;

  /// Combined size of all snapshots, in bytes.
  final int totalBytes;

  bool get hasBackup => latest != null;
}
