import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/sync/sync_folder.dart';

const _channel = MethodChannel('app.nowpill/sync');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('iOS sync handle', () {
    test('round-trips bookmark and label', () {
      final handle = encodeIosSyncHandle(
        bookmark: 'Ym9va21hcms=',
        label: 'iCloud Drive',
      );
      expect(handle, startsWith('ios:'));
      final decoded = decodeIosSyncHandle(handle);
      expect(decoded?.bookmark, 'Ym9va21hcms=');
      expect(decoded?.label, 'iCloud Drive');
    });

    test('returns null for malformed or non-iOS handles', () {
      expect(decodeIosSyncHandle('ios:not-json'), isNull);
      expect(decodeIosSyncHandle('ios:{"label":"x"}'), isNull);
      expect(decodeIosSyncHandle('/tmp/nowpill'), isNull);
      expect(decodeIosSyncHandle('content://tree/1'), isNull);
    });
  });

  group('IosBookmarkSyncFolder', () {
    late List<MethodCall> calls;
    late List<Object?>? readResult;
    late Object? isAccessibleResult;

    setUp(() {
      calls = [];
      readResult = [
        {'name': 'nowpill-sync-b.json', 'content': '{"schemaVersion": 16}'},
        {'name': 'broken.json'},
      ];
      isAccessibleResult = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (call) async {
            calls.add(call);
            return switch (call.method) {
              'isAccessible' => isAccessibleResult,
              'readOthers' => readResult,
              'write' => null,
              _ => null,
            };
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(_channel, null),
      );
    });

    IosBookmarkSyncFolder folder() =>
        IosBookmarkSyncFolder(bookmark: 'Ym9va21hcms=', label: 'iCloud Drive');

    test('exposes label and a round-trippable handle', () {
      final f = folder();
      expect(f.displayName, 'iCloud Drive');
      final decoded = decodeIosSyncHandle(f.handle);
      expect(decoded?.bookmark, 'Ym9va21hcms=');
      expect(decoded?.label, 'iCloud Drive');
    });

    test('isAccessible forwards the bookmark', () async {
      expect(await folder().isAccessible(), isTrue);
      expect(calls.single.method, 'isAccessible');
      expect(calls.single.arguments, {'bookmark': 'Ym9va21hcms='});
    });

    test('isAccessible is false when the channel throws', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (call) async {
            throw PlatformException(code: 'stale-bookmark');
          });
      expect(await folder().isAccessible(), isFalse);
    });

    test(
      'readOthers parses file maps and skips entries without content',
      () async {
        final files = await folder().readOthers('nowpill-sync-a.json');
        expect(files, hasLength(1));
        expect(files.single.name, 'nowpill-sync-b.json');
        expect(files.single.content, '{"schemaVersion": 16}');
        expect(calls.single.arguments, {
          'bookmark': 'Ym9va21hcms=',
          'exclude': 'nowpill-sync-a.json',
        });
      },
    );

    test('write forwards file name and content', () async {
      await folder().write('nowpill-sync-a.json', '{"data": {}}');
      expect(calls.single.method, 'write');
      expect(calls.single.arguments, {
        'bookmark': 'Ym9va21hcms=',
        'fileName': 'nowpill-sync-a.json',
        'content': '{"data": {}}',
      });
    });
  });

  group('platform gating', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('iOS and Android are supported, Linux is not', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(isSyncFolderSupported, isTrue);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(isSyncFolderSupported, isTrue);
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      expect(isSyncFolderSupported, isFalse);
    });

    test(
      'iOS picker returns a bookmark folder, cancellation returns null',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        var picked = <String, Object?>{
          'bookmark': 'Ym9vaw==',
          'label': 'iCloud',
        };
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(_channel, (call) async {
              expect(call.method, 'pickFolder');
              return picked;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(_channel, null),
        );

        final folder = await pickSyncFolder();
        expect(folder, isA<IosBookmarkSyncFolder>());
        expect(folder!.displayName, 'iCloud');
        expect(decodeIosSyncHandle(folder.handle)?.bookmark, 'Ym9vaw==');

        picked = {}; // picker cancelled or returned no bookmark
        expect(await pickSyncFolder(), isNull);
      },
    );

    test('Android picker still returns a SAF folder', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (call) async {
            expect(call.method, 'pickFolder');
            return {'uri': 'content://tree/1', 'label': 'Sync'};
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(_channel, null),
      );

      final folder = await pickSyncFolder();
      expect(folder, isA<SafSyncFolder>());
      expect(folder!.displayName, 'Sync');
      expect(folder.handle, 'content://tree/1');
    });

    test('handle resolver keeps legacy handles working', () {
      expect(syncFolderFromHandle('/tmp/sync'), isA<IoSyncFolder>());
      expect(syncFolderFromHandle('content://tree/1'), isA<SafSyncFolder>());
      final ios = IosBookmarkSyncFolder(bookmark: 'Ym9vaw==', label: 'iCloud');
      final resolved = syncFolderFromHandle(ios.handle);
      expect(resolved, isA<IosBookmarkSyncFolder>());
      expect(resolved!.displayName, 'iCloud');
      expect(syncFolderFromHandle('ios:not-json'), isNull);
    });
  });
}
