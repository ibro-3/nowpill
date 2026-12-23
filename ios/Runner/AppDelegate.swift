import Flutter
import UIKit
import UniformTypeIdentifiers
import WidgetKit
// Required so notification Done/Snooze actions can run in a background
// isolate (Phase 22): the action engine needs the plugin registrant callback.
import flutter_local_notifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var deepLinkChannel: FlutterMethodChannel?
  private var widgetChannel: FlutterMethodChannel?
  private var syncChannel: FlutterMethodChannel?
  private var syncHandler: SyncFolderHandler?
  private var pendingDeepLink: String?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Cold-start link: delivered in launchOptions before the engine exists.
    if let url = launchOptions?[.url] as? URL {
      pendingDeepLink = url.absoluteString
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    // Makes plugin communication available in the notification-action isolate.
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { (registry) in
      GeneratedPluginRegistrant.register(with: registry)
    }
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    // nowpill:// links: Flutter asks for the cold-start URI once and then
    // receives later links over the same channel.
    let channel = FlutterMethodChannel(
      name: "app.nowpill/deep_links",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "initialUri" {
        result(self?.pendingDeepLink)
        self?.pendingDeepLink = nil
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    deepLinkChannel = channel

    // Home-screen widget bridge: persist the snapshot into the shared App
    // Group and reload WidgetKit timelines. The extension target reads the
    // same key (see ios/NowPillWidget). Guarded: unsigned/dev builds without
    // the App Group entitlement simply get no widget, never a crash.
    let widgetChannel = FlutterMethodChannel(
      name: "app.nowpill/widget",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    widgetChannel.setMethodCallHandler { call, result in
      if call.method == "updateSnapshot", let json = call.arguments as? String {
        UserDefaults(suiteName: "group.app.nowpill")?
          .set(json, forKey: "nowpill_widget_snapshot")
        WidgetCenter.shared.reloadTimelines(ofKind: "app.nowpill.today")
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    self.widgetChannel = widgetChannel

    // Folder-sync bridge: security-scoped bookmarks + envelope file IO.
    // Mirrors the Android SAF channel in MainActivity (Phase 19).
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
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if let channel = deepLinkChannel {
      channel.invokeMethod("openUri", arguments: url.absoluteString)
    } else {
      pendingDeepLink = url.absoluteString
    }
    return super.application(app, open: url, options: options)
  }
}

/// Folder-sync bridge: resolves security-scoped bookmarks and reads/writes
/// NowPill envelope files. Mirrors the Android SAF channel in MainActivity.
final class SyncFolderHandler: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
  private var pendingPick: FlutterResult?
  private weak var activePicker: UIDocumentPickerViewController?
  private var pickToken = 0

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "pickFolder":
      if pendingPick != nil {
        guard activePicker == nil else {
          result(FlutterError(code: "busy", message: "A folder pick is already in progress", details: nil))
          return
        }
        // A previous sheet was dismissed without a delegate callback.
        pendingPick = nil
      }
      pendingPick = result
      pickToken += 1
      let token = pickToken
      let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
      picker.delegate = self
      picker.allowsMultipleSelection = false
      picker.presentationController?.delegate = self
      activePicker = picker
      guard let presenter = topViewController() else {
        pendingPick = nil
        activePicker = nil
        result(FlutterError(code: "no_presenter", message: "No view controller to present from", details: nil))
        return
      }
      // An interactive dismissal or a failed presentation must not strand the
      // Dart future (and the busy state) forever.
      DispatchQueue.main.asyncAfter(deadline: .now() + 600) { [weak self] in
        guard let self, self.pickToken == token, let pending = self.pendingPick else { return }
        self.pendingPick = nil
        self.activePicker = nil
        pending(nil)
      }
      presenter.present(picker, animated: true)
    case "isAccessible":
      withFolder(call, result) { url in
        result(FileManager.default.fileExists(atPath: url.path))
      }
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
    guard pendingPick != nil else { return }
    guard let url = urls.first else {
      finishPick(nil)
      return
    }
    let accessed = url.startAccessingSecurityScopedResource()
    defer {
      if accessed { url.stopAccessingSecurityScopedResource() }
    }
    do {
      let bookmark = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
      finishPick(["bookmark": bookmark.base64EncodedString(), "label": url.lastPathComponent])
    } catch {
      finishPick(FlutterError(code: "pick_failed", message: "\(error)", details: nil))
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finishPick(nil)
  }

  /// Swipe-down dismissal bypasses the picker delegate; without this the
  /// stored FlutterResult would never complete.
  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    finishPick(nil)
  }

  /// Completes the pending pick exactly once and invalidates the timeout.
  private func finishPick(_ value: Any?) {
    pickToken += 1
    activePicker = nil
    let result = pendingPick
    pendingPick = nil
    result?(value)
  }

  /// Resolves the bookmark, starts security-scoped access, runs [body], stops.
  private func withFolder(_ call: FlutterMethodCall, _ result: @escaping FlutterResult, _ body: (URL) -> Void) {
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
      defer {
        if accessed { url.stopAccessingSecurityScopedResource() }
      }
      body(url)
    } catch {
      result(FlutterError(code: "folder_unavailable", message: "\(error)", details: nil))
    }
  }

  private func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    var controller = scenes.flatMap { $0.windows }.first { $0.isKeyWindow }?.rootViewController
    while let presented = controller?.presentedViewController {
      controller = presented
    }
    return controller
  }
}
