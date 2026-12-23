import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../core/l10n/service_strings.dart';
import 'sync_folder_base.dart';

export 'sync_folder_base.dart';

/// Filesystem folder backed by `dart:io`.
class IoSyncFolder implements SyncFolder {
  IoSyncFolder(this.path);

  final String path;

  @override
  String get handle => path;

  @override
  String get displayName => p.basename(path);

  @override
  Future<bool> isAccessible() => Future.value(Directory(path).existsSync());

  @override
  Future<List<SyncRemoteFile>> readOthers(String ownFileName) async {
    final dir = Directory(path);
    if (!dir.existsSync()) return const [];
    final result = <SyncRemoteFile>[];
    for (final entry in dir.listSync()) {
      if (entry is! File) continue;
      final name = p.basename(entry.path);
      if (!isSyncFileName(name) || name == ownFileName) continue;
      try {
        result.add(
          SyncRemoteFile(name: name, content: entry.readAsStringSync()),
        );
      } catch (_) {
        // Unreadable/partial file (mid-copy): skip; next poll retries.
      }
    }
    return result;
  }

  @override
  Future<void> write(String fileName, String content) async {
    // Write-then-rename so readers never observe a half-written envelope.
    // Synchronous IO: the envelope is small and this keeps the operation
    // atomic from the caller's perspective (no interleaved partial reads).
    final target = File(p.join(path, fileName));
    final temp = File(p.join(path, '$fileName.tmp'));
    temp.writeAsStringSync(content, flush: true);
    temp.renameSync(target.path);
  }
}

/// Android folder backed by a persisted SAF tree URI. The native side
/// (MainActivity) resolves the tree via DocumentFile.
class SafSyncFolder implements SyncFolder {
  SafSyncFolder(this.treeUri, {MethodChannel? channel, this._label})
    : _channel = channel ?? const MethodChannel('app.nowpill/sync');

  final String treeUri;
  final MethodChannel _channel;
  final String? _label;
  @override
  String get handle => treeUri;

  @override
  String get displayName =>
      _label ?? Uri.tryParse(treeUri)?.pathSegments.lastOrNull ?? 'Folder';

  @override
  Future<bool> isAccessible() async {
    try {
      return await _channel.invokeMethod<bool>('isAccessible', treeUri) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<SyncRemoteFile>> readOthers(String ownFileName) async {
    final raw = await _channel.invokeMethod<List<Object?>>('readOthers', {
      'treeUri': treeUri,
      'exclude': ownFileName,
    });
    if (raw == null) return const [];
    final result = <SyncRemoteFile>[];
    for (final item in raw.whereType<Map<Object?, Object?>>()) {
      final name = item['name'] as String?;
      final content = item['content'] as String?;
      if (name == null || content == null) continue;
      result.add(SyncRemoteFile(name: name, content: content));
    }
    return result;
  }

  @override
  Future<void> write(String fileName, String content) async {
    await _channel.invokeMethod<void>('write', {
      'treeUri': treeUri,
      'fileName': fileName,
      'content': content,
    });
  }
}

/// iOS folder backed by a security-scoped bookmark. The native side
/// (AppDelegate) resolves the bookmark and performs the file operations.
class IosBookmarkSyncFolder implements SyncFolder {
  IosBookmarkSyncFolder({
    required this.bookmark,
    required this.label,
    MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel('app.nowpill/sync');

  final String bookmark;
  final String label;
  final MethodChannel _channel;

  @override
  String get handle => encodeIosSyncHandle(bookmark: bookmark, label: label);

  @override
  String get displayName => label;

  @override
  Future<bool> isAccessible() async {
    try {
      return await _channel.invokeMethod<bool>('isAccessible', {
            'bookmark': bookmark,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<SyncRemoteFile>> readOthers(String ownFileName) async {
    final raw = await _channel.invokeMethod<List<Object?>>('readOthers', {
      'bookmark': bookmark,
      'exclude': ownFileName,
    });
    if (raw == null) return const [];
    final result = <SyncRemoteFile>[];
    for (final item in raw.whereType<Map<Object?, Object?>>()) {
      final name = item['name'] as String?;
      final content = item['content'] as String?;
      if (name == null || content == null) continue;
      result.add(SyncRemoteFile(name: name, content: content));
    }
    return result;
  }

  @override
  Future<void> write(String fileName, String content) async {
    await _channel.invokeMethod<void>('write', {
      'bookmark': bookmark,
      'fileName': fileName,
      'content': content,
    });
  }
}

/// Whether folder sync can work on this platform.
bool get isSyncFolderSupported {
  return defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
}

/// Picks a sync folder using the platform-appropriate mechanism. Returns null
/// when the user cancels. Android opens the SAF tree picker (persistable
/// permission); iOS opens the document picker and returns a bookmark.
Future<SyncFolder?> pickSyncFolder({MethodChannel? channel}) async {
  if (defaultTargetPlatform != TargetPlatform.android &&
      defaultTargetPlatform != TargetPlatform.iOS) {
    return null;
  }
  final syncChannel = channel ?? const MethodChannel('app.nowpill/sync');
  final result = await syncChannel.invokeMethod<Map<Object?, Object?>>(
    'pickFolder',
  );
  if (result == null) return null;

  if (defaultTargetPlatform == TargetPlatform.iOS) {
    final bookmark = result['bookmark'] as String?;
    if (bookmark == null || bookmark.isEmpty) return null;
    return IosBookmarkSyncFolder(
      bookmark: bookmark,
      label:
          result['label'] as String? ?? ServiceStrings.current.folderFallback,
      channel: syncChannel,
    );
  }

  final uri = result['uri'] as String?;
  if (uri == null) return null;
  return SafSyncFolder(
    uri,
    channel: syncChannel,
    label: result['label'] as String? ?? ServiceStrings.current.folderFallback,
  );
}

/// Rebuilds a [SyncFolder] from a persisted handle.
SyncFolder? syncFolderFromHandle(String handle) {
  if (handle.isEmpty) return null;
  if (handle.startsWith(iosSyncHandlePrefix)) {
    final ios = decodeIosSyncHandle(handle);
    if (ios == null) return null;
    return IosBookmarkSyncFolder(bookmark: ios.bookmark, label: ios.label);
  }
  if (handle.startsWith('content://')) return SafSyncFolder(handle);
  return IoSyncFolder(handle);
}

const iosSyncHandlePrefix = 'ios:';

/// Opaque settings handle for an iOS security-scoped bookmark.
String encodeIosSyncHandle({required String bookmark, required String label}) =>
    '$iosSyncHandlePrefix${jsonEncode({'bookmark': bookmark, 'label': label})}';

/// Returns null when [handle] is not a valid iOS bookmark handle.
({String bookmark, String label})? decodeIosSyncHandle(String handle) {
  if (!handle.startsWith(iosSyncHandlePrefix)) return null;
  try {
    final decoded = jsonDecode(handle.substring(iosSyncHandlePrefix.length));
    if (decoded is! Map<String, Object?>) return null;
    final bookmark = decoded['bookmark'];
    final label = decoded['label'];
    if (bookmark is! String || bookmark.isEmpty) return null;
    return (bookmark: bookmark, label: label is String ? label : 'Folder');
  } catch (_) {
    return null;
  }
}
