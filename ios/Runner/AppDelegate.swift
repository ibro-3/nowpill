import Flutter
import UIKit
import WidgetKit
// Required so notification Done/Snooze actions can run in a background
// isolate (Phase 22): the action engine needs the plugin registrant callback.
import flutter_local_notifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var deepLinkChannel: FlutterMethodChannel?
  private var widgetChannel: FlutterMethodChannel?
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
