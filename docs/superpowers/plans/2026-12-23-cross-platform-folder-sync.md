# Cross-Platform Folder Sync (iOS) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the existing folder-sync transport work on iOS, so iPhone and Android devices can share the same per-device envelope folder (iCloud Drive, Syncthing, Dropbox, …) without a server or account.

**Architecture:** The merge engine and coordinator are already transport-agnostic (`SyncCoordinator` + `SyncFolder`). iOS gets a new `SyncFolder` implementation backed by a security-scoped bookmark and a `app.nowpill/sync` method channel, mirroring the Android SAF implementation. No merge, schema or coordinator logic changes.

**Tech Stack:** Flutter/Dart 3.14+, Swift/UIKit (`UIDocumentPickerViewController`, bookmark data), existing Drift/SQLite stack.

**Spec:** `docs/competitor-gap-audit-2026-12-23.md` (P0 item 1)

## P0 context

| P0 item | Plan | Status |
| --- | --- | --- |
| 1. Cross-device sync on iOS | this plan | ready |
| 2. Shipped iOS parity (widget target, HealthKit, ongoing timer notification) | separate plan | needs macOS/Xcode |
| 3. Importers from HabitKit/Habitify/TickTick/Daylio | separate plan | needs pinned export formats |
| 4. Web/desktop access | separate plan | platform-expansion spike |

This plan delivers P0-1 only: one subsystem that ships working, testable software on its own.

## Global Constraints

- Flutter 3.50+ / Dart 3.14+; Android and iOS are the only shipped platforms.
- No new dependencies: use `dart:convert`, `flutter/services`, and the existing `app.nowpill/sync` channel.
- Android SAF behaviour must not change: `SafSyncFolder` keeps its `treeUri` argument shapes.
- All habit data stays on-device; sync is a user-chosen folder, never a NowPill server.
- Every user-visible string changes in all four ARBs (`app_en`, `app_es`, `app_pt`, `app_ar`) together; run `flutter gen-l10n` afterwards.
- Generated files (`*.g.dart`, `*.freezed.dart`, `*.drift.dart`, l10n classes) are gitignored; never commit them.
- Handle format is forward-compatible: old path and `content://` handles must still resolve.
- Envelope files are per-device (`nowpill-sync-<deviceId>.json`); a device never writes another device's file.

## File Structure

| File | Responsibility |
| --- | --- |
| `lib/data/sync/sync_folder.dart` | Handle codec, `IosBookmarkSyncFolder`, platform gating and picker |
| `ios/Runner/AppDelegate.swift` | Registers the `app.nowpill/sync` channel and the iOS folder handler |
| `test/data/sync_ios_folder_test.dart` | Codec + transport unit tests (mock method channel) |
| `test/features/settings_sync_test.dart` | Settings section renders on iOS |
| `lib/l10n/app_en.arb`, `app_es.arb`, `app_pt.arb`, `app_ar.arb` | `syncUnsupported` copy |
| `README.md` | Sync bullet no longer says Android-only |

## Review Focus

- A bookmark goes stale after reinstall, folder move or iCloud re-login → sync must report `folderUnavailable` and let the user re-pick, never crash.
- Security-scoped access is not started/stopped around each operation → reads fail or access leaks; resolve + `startAccessingSecurityScopedResource()` + `defer stop` in every Swift operation.
- iCloud Drive files materialise lazily → a per-file read error is skipped and retried next poll, exactly like a partial Android copy.
- The user cancels the picker → `pickSyncFolder()` returns null and Settings shows no snackbar.
- A remote envelope is malformed or non-UTF8 → skip that file, keep merging the rest.
- Legacy handles (`/path`, `content://…`) still resolve after the codec is added.

---

### Task 1: iOS sync handle codec

**Files:**
- Modify: `lib/data/sync/sync_folder.dart`
- Test: `test/data/sync_ios_folder_test.dart` (create)

**Interfaces:**
- Produces:
  - `String encodeIosSyncHandle({required String bookmark, required String label})`
  - `({String bookmark, String label})? decodeIosSyncHandle(String handle)`
  - Handle format: `ios:` + JSON object with string keys `bookmark` and `label`.

- [ ] **Step 1: Write the failing test**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/sync/sync_folder.dart';

void main() {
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
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/data/sync_ios_folder_test.dart`
Expected: FAIL; `encodeIosSyncHandle` is not defined.

- [ ] **Step 3: Implement the codec in `lib/data/sync/sync_folder.dart`**

```dart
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
```

Add `import 'dart:convert';` at the top.

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/data/sync_ios_folder_test.dart`
Expected: PASS (2 tests).

- [ ] **Step 5: Commit**

```bash
git add lib/data/sync/sync_folder.dart test/data/sync_ios_folder_test.dart
git commit -m "feat(sync): add iOS bookmark handle codec"
```

---

### Task 2: `IosBookmarkSyncFolder` transport

**Files:**
- Modify: `lib/data/sync/sync_folder.dart`
- Test: `test/data/sync_ios_folder_test.dart`

**Interfaces:**
- Consumes: `encodeIosSyncHandle`, `decodeIosSyncHandle` (Task 1).
- Produces:
  - `class IosBookmarkSyncFolder implements SyncFolder`
  - Constructor: `IosBookmarkSyncFolder({required String bookmark, required String label, MethodChannel? channel})`
  - Channel methods and arguments:
    - `isAccessible` → `{'bookmark': String}` → `bool?`
    - `readOthers` → `{'bookmark': String, 'exclude': String}` → `List<Object?>?` of `{'name': String, 'content': String}`
    - `write` → `{'bookmark': String, 'fileName': String, 'content': String}` → `null`

- [ ] **Step 1: Write the failing test**

Add `import 'package:flutter/services.dart';` and
`const _channel = MethodChannel('app.nowpill/sync');` at the top of
`test/data/sync_ios_folder_test.dart`, then add this group inside the existing
`main()`:

```dart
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

    IosBookmarkSyncFolder folder() => IosBookmarkSyncFolder(
      bookmark: 'Ym9va21hcms=',
      label: 'iCloud Drive',
    );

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

    test('readOthers parses file maps and skips entries without content', () async {
      final files = await folder().readOthers('nowpill-sync-a.json');
      expect(files, hasLength(1));
      expect(files.single.name, 'nowpill-sync-b.json');
      expect(files.single.content, '{"schemaVersion": 16}');
      expect(calls.single.arguments, {
        'bookmark': 'Ym9va21hcms=',
        'exclude': 'nowpill-sync-a.json',
      });
    });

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
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/data/sync_ios_folder_test.dart`
Expected: FAIL; `IosBookmarkSyncFolder` is not defined.

- [ ] **Step 3: Implement `IosBookmarkSyncFolder` in `lib/data/sync/sync_folder.dart`**

```dart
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
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/data/sync_ios_folder_test.dart`
Expected: PASS (7 tests).

- [ ] **Step 5: Commit**

```bash
git add lib/data/sync/sync_folder.dart test/data/sync_ios_folder_test.dart
git commit -m "feat(sync): add iOS bookmark sync folder"
```

---

### Task 3: Platform gating and picker

**Files:**
- Modify: `lib/data/sync/sync_folder.dart:113-144`
- Test: `test/data/sync_ios_folder_test.dart`

**Interfaces:**
- Consumes: `IosBookmarkSyncFolder` (Task 2).
- Produces:
  - `bool get isSyncFolderSupported` → true on Android and iOS.
  - `Future<SyncFolder?> pickSyncFolder({MethodChannel? channel})` (rename the existing `safChannel` parameter; no call site passes it).
  - `SyncFolder? syncFolderFromHandle(String handle)` resolves `ios:` before `content://` and paths.

- [ ] **Step 1: Write the failing test**

Add these groups inside the existing `main()`:

```dart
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

  test('iOS picker returns a bookmark folder, cancellation returns null',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    var picked = <String, Object?>{'bookmark': 'Ym9vaw==', 'label': 'iCloud'};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          expect(call.method, 'pickFolder');
          return picked;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, null),
    );

    final folder = await pickSyncFolder();
    expect(folder, isA<IosBookmarkSyncFolder>());
    expect(folder!.displayName, 'iCloud');
    expect(decodeIosSyncHandle(folder.handle)?.bookmark, 'Ym9vaw==');

    picked = {}; // picker cancelled or returned no bookmark
    expect(await pickSyncFolder(), isNull);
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
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/data/sync_ios_folder_test.dart`
Expected: FAIL; iOS is not reported as supported and the picker returns null.

- [ ] **Step 3: Update the gating, picker and resolver**

```dart
bool get isSyncFolderSupported {
  return defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
}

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
      label: result['label'] as String? ?? ServiceStrings.current.folderFallback,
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

SyncFolder? syncFolderFromHandle(String handle) {
  if (handle.isEmpty) return null;
  final ios = decodeIosSyncHandle(handle);
  if (ios != null) {
    return IosBookmarkSyncFolder(bookmark: ios.bookmark, label: ios.label);
  }
  if (handle.startsWith('content://')) return SafSyncFolder(handle);
  return IoSyncFolder(handle);
}
```

Delete the now-duplicated old bodies. The `import 'package:flutter/foundation.dart'` already exists for `defaultTargetPlatform`.

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/data/sync_ios_folder_test.dart test/features/settings_sync_test.dart`
Expected: PASS; all existing Android settings tests still pass.

- [ ] **Step 5: Commit**

```bash
git add lib/data/sync/sync_folder.dart test/data/sync_ios_folder_test.dart
git commit -m "feat(sync): enable folder sync on iOS"
```

---

### Task 4: Swift bookmark channel handler

**Files:**
- Modify: `ios/Runner/AppDelegate.swift`
- Test: manual QA (no iOS test runner in this environment)

**Interfaces:**
- Consumes: the Dart channel contract from Task 2 (`pickFolder`, `isAccessible`, `readOthers`, `write`).
- Produces: `final class SyncFolderHandler: NSObject, UIDocumentPickerDelegate` and its registration on channel `app.nowpill/sync`.

- [ ] **Step 1: Implement the handler in `ios/Runner/AppDelegate.swift`**

Use `import UniformTypeIdentifiers` and `import Flutter`. The handler must:

```swift
final class SyncFolderHandler: NSObject, UIDocumentPickerDelegate {
  private var pendingPick: FlutterResult?

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "pickFolder":
      guard pendingPick == nil else {
        result(FlutterError(code: "busy", message: "A folder pick is already in progress", details: nil))
        return
      }
      pendingPick = result
      let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
      picker.delegate = self
      picker.allowsMultipleSelection = false
      topViewController()?.present(picker, animated: true)
    case "isAccessible":
      withFolder(call, result) { url in result(FileManager.default.fileExists(atPath: url.path)) }
    case "readOthers":
      withFolder(call, result) { url in
        let args = call.arguments as? [String: Any]
        let exclude = args?["exclude"] as? String
        let entries = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
        var files: [[String: String]] = []
        for entry in entries {
          let name = entry.lastPathComponent
          guard name.hasPrefix("nowpill-sync-"), name.hasSuffix(".json"), name != exclude else { continue }
          // A lazily-downloaded iCloud file can fail: skip and retry next poll.
          if let content = try? String(contentsOf: entry, encoding: .utf8) {
            files.append(["name": name, "content": content])
          }
        }
        result(files)
      }
    case "write":
      withFolder(call, result) { url in
        let args = call.arguments as? [String: Any]
        guard let fileName = args?["fileName"] as? String,
              let content = args?["content"] as? String else {
          result(FlutterError(code: "write_failed", message: "Missing arguments", details: nil))
          return
        }
        do {
          try content.write(to: url.appendingPathComponent(fileName), atomically: true, encoding: .utf8)
          result(nil)
        } catch {
          result(FlutterError(code: "write_failed", message: "\(error)", details: nil))
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    defer { pendingPick = nil }
    guard let result = pendingPick, let url = urls.first else { result(nil); return }
    let accessed = url.startAccessingSecurityScopedResource()
    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
    do {
      let bookmark = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
      result(["bookmark": bookmark.base64EncodedString(), "label": url.lastPathComponent])
    } catch {
      result(FlutterError(code: "pick_failed", message: "\(error)", details: nil))
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    pendingPick?(nil)
    pendingPick = nil
  }

  /// Resolves the bookmark, starts security-scoped access, runs [body], stops.
  private func withFolder(_ call: FlutterMethodCall, _ result: @escaping FlutterResult, _ body: (URL) throws -> Void) {
    guard let args = call.arguments as? [String: Any],
          let encoded = args["bookmark"] as? String,
          let data = Data(base64Encoded: encoded) else {
      result(FlutterError(code: "bad_bookmark", message: "Missing bookmark", details: nil))
      return
    }
    var stale = false
    do {
      let url = try URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
      guard !stale else {
        result(FlutterError(code: "stale_bookmark", message: "Pick the folder again", details: nil))
        return
      }
      let accessed = url.startAccessingSecurityScopedResource()
      defer { if accessed { url.stopAccessingSecurityScopedResource() } }
      try body(url)
    } catch {
      result(FlutterError(code: "folder_unavailable", message: "\(error)", details: nil))
    }
  }

  private func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    var controller = scenes.flatMap { $0.windows }.first { $0.isKeyWindow }?.rootViewController
    while let presented = controller?.presentedViewController { controller = presented }
    return controller
  }
}
```

- [ ] **Step 2: Register it in `didInitializeImplicitFlutterEngine`**

Add next to the existing widget channel:

```swift
let syncChannel = FlutterMethodChannel(
  name: "app.nowpill/sync",
  binaryMessenger: engineBridge.applicationRegistrar.messenger()
)
let syncHandler = SyncFolderHandler()
syncChannel.setMethodCallHandler { call, result in
  syncHandler.handle(call, result: result)
}
self.syncHandler = syncHandler
self.syncChannel = syncChannel
```

Add `private var syncChannel: FlutterMethodChannel?` and `private var syncHandler: SyncFolderHandler?` to `AppDelegate`.

- [ ] **Step 3: Build on macOS**

Run: `flutter build ios --debug --no-codesign`
Expected: build succeeds. On Linux this step cannot run; record it as pending in the PR.

- [ ] **Step 4: Manual QA on a device/simulator**

1. Settings → Sync → enable → pick an iCloud Drive folder; expect the folder label and no error.
2. Check in a habit; expect `nowpill-sync-<device>.json` in the folder within ~30 s.
3. Copy another device's envelope into the folder; expect its rows to merge within ~30 s.
4. Move/delete the folder, then open Settings; expect "folder unavailable", not a crash.
5. Re-pick the folder; expect sync to resume.

Record the results in the PR description.

- [ ] **Step 5: Commit**

```bash
git add ios/Runner/AppDelegate.swift
git commit -m "feat(sync): add iOS bookmark folder bridge"
```

---

### Task 5: Settings copy, translations and docs

**Files:**
- Modify: `lib/l10n/app_en.arb`, `lib/l10n/app_es.arb`, `lib/l10n/app_pt.arb`, `lib/l10n/app_ar.arb`
- Modify: `README.md:115-118` (sync bullet) and `README.md:256-258` (Notes)
- Test: `test/features/settings_sync_test.dart`

**Interfaces:**
- Consumes: platform gating (Task 3).
- Produces: `syncUnsupported` no longer claims iOS is unsupported; no API change.

- [ ] **Step 1: Write the failing widget test**

Add to `test/features/settings_sync_test.dart` next to the existing Android test:

```dart
testWidgets('sync section is available on iOS', (tester) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  await pumpScreen(tester);
  expect(find.text('Folder sync'), findsOneWidget);
  expect(find.textContaining('Folder sync needs'), findsNothing);
});
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/features/settings_sync_test.dart`
Expected: FAIL; iOS currently renders `syncUnsupported`.

- [ ] **Step 3: Update the ARBs and README**

Replace `syncUnsupported` in each ARB:

- en: `"Folder sync needs Android, iOS, desktop, or a Chromium browser (Chrome/Edge). Elsewhere, use Export/Import below."`
- es: `"La sincronización por carpeta necesita Android, iOS, escritorio o un navegador Chromium (Chrome/Edge). En otros lugares, usa Exportar/Importar."`
- pt: `"A sincronização por pasta precisa de Android, iOS, desktop ou um navegador Chromium (Chrome/Edge). Em outros lugares, use Exportar/Importar."`
- ar: `"مزامنة المجلد تحتاج إلى Android أو iOS أو سطح المكتب أو متصفح Chromium (Chrome/Edge). في الأماكن الأخرى، استخدم التصدير/الاستيراد."`

In `README.md`, change the sync bullet's "optional folder sync through a user-chosen folder" line to say it works on Android and iOS, and update the Notes line that says folder sync is Android-only.

- [ ] **Step 4: Regenerate and verify**

Run: `flutter gen-l10n`
Then: `flutter test test/features/settings_sync_test.dart test/data/sync_ios_folder_test.dart`
Then: `python3 tool/translation_report.py`
Expected: all tests pass; the translation report shows no new missing entries.

- [ ] **Step 5: Commit**

```bash
git add lib/l10n/app_en.arb lib/l10n/app_es.arb lib/l10n/app_pt.arb lib/l10n/app_ar.arb README.md test/features/settings_sync_test.dart
git commit -m "docs(sync): note iOS folder sync support"
```

---

## Final verification

- [ ] `flutter analyze` clean.
- [ ] `dart format --output=none --set-exit-if-changed lib test` clean.
- [ ] `flutter test` full suite passes.
- [ ] `flutter build ios --debug --no-codesign` (macOS) passes.
- [ ] Manual QA checklist from Task 4 recorded.
