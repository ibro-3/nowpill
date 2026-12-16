import 'dart:io';

import 'package:drift/native.dart';

import '../sync/device_identity.dart';
import 'app_database.dart';
import 'connection_native.dart';

/// Opens the app database from a headless background isolate (widget and
/// notification actions), where no Riverpod container exists.
///
/// Both handlers used to open it by hand and disagreed about the device
/// identity bootstrapping; this is the one path.
Future<AppDatabase> openBackgroundDatabase() async {
  final deviceId = await loadOrCreateDeviceId();
  return AppDatabase.withExecutor(
    NativeDatabase(File(await resolveDatabasePath())),
    deviceId: deviceId,
  );
}
