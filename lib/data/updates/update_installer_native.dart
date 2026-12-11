import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';

import '../../domain/update_checker.dart';
import 'update_installer_base.dart';

/// Android uses the system DownloadManager and an install intent.
class AndroidUpdateInstaller extends UpdateInstaller {
  const AndroidUpdateInstaller();

  static const MethodChannel _channel = MethodChannel('app.nowpill/update');

  @override
  bool get supportsInstall => true;

  @override
  Future<String> download(
    ReleaseAsset asset, {
    void Function(double progress)? onProgress,
  }) async {
    final id = await _channel.invokeMethod<int>('download', {
      'url': asset.url,
      'fileName': asset.name,
    });
    if (id == null) throw StateError('No download id returned');
    final deadline = DateTime.now().add(const Duration(minutes: 10));
    while (DateTime.now().isBefore(deadline)) {
      final status = await _channel.invokeMapMethod<String, Object>(
        'status',
        id,
      );
      final code = status?['status'];
      if (code == 4) return id.toString(); // DownloadManager.STATUS_SUCCESSFUL
      if (code == 5 || code == 16) {
        throw StateError('Download failed');
      }
      final received = (status?['received'] as int?) ?? 0;
      final total = (status?['total'] as int?) ?? 0;
      onProgress?.call(total > 0 ? received / total : 0);
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    throw TimeoutException('Update download timed out');
  }

  @override
  Future<bool> install(
    String handle, {
    String? expectedSha256,
    String? fileName,
  }) async {
    final installed = await _channel.invokeMethod<bool>('verifyAndInstall', {
      'id': int.tryParse(handle),
      'sha256': expectedSha256,
      'fileName': fileName,
    });
    if (installed == true) return true;
    // The user may need to grant "install unknown apps" first.
    if (!await canInstall()) await openInstallSettings();
    return false;
  }

  @override
  Future<String?> preferredAbi() async {
    final abis = await _channel.invokeMethod<List<dynamic>>('abis');
    if (abis == null || abis.isEmpty) return null;
    return abis.first.toString();
  }

  @override
  Future<bool> canInstall() async =>
      await _channel.invokeMethod<bool>('canInstall') ?? false;

  @override
  Future<void> openInstallSettings() =>
      _channel.invokeMethod<void>('openInstallSettings');
}

UpdateInstaller createUpdateInstaller() {
  if (defaultTargetPlatform == TargetPlatform.android) {
    return const AndroidUpdateInstaller();
  }
  return const UnsupportedUpdateInstaller();
}

/// Used on platforms without an in-app download path (web, iOS, macOS, Windows).
class UnsupportedUpdateInstaller extends UpdateInstaller {
  const UnsupportedUpdateInstaller();

  @override
  bool get supportsInstall => false;

  @override
  Future<String> download(
    ReleaseAsset asset, {
    void Function(double progress)? onProgress,
  }) async => throw UnsupportedError(
    'Updates are downloaded from the releases page on this platform',
  );

  @override
  Future<bool> install(
    String handle, {
    String? expectedSha256,
    String? fileName,
  }) async => false;
}
