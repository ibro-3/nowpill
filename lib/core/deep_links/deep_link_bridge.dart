import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/deep_link_parser.dart';

/// Receives `nowpill://` URIs from the native side and exposes the latest one
/// to the app root, which forwards it to go_router.
///
/// Native sends `initialUri` once when the engine starts (cold link) and
/// `openUri` for links delivered while the app is running. A link that arrives
/// before onboarding is kept until the redirect has finished.
class DeepLinkBridge extends ChangeNotifier {
  DeepLinkBridge({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('app.nowpill/deep_links');

  /// Process-wide instance shared by the app root and service callbacks.
  static final instance = DeepLinkBridge();

  /// Written by the notification background isolate when a plain reminder tap
  /// launches the app; consumed once on the next startup.
  static const pendingRouteKey = 'pendingDeepLink';

  final MethodChannel _channel;
  String? _pending;
  bool _started = false;

  /// The most recent unhandled URI, if any.
  String? get pending => _pending;

  /// Registers the channel handler and asks native for a cold-start URI.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    _channel.setMethodCallHandler(_onCall);
    try {
      final initial = await _channel.invokeMethod<String>('initialUri');
      if (initial != null) _set(initial);
    } on MissingPluginException catch (_) {
      // Web/tests have no native channel; in-app navigation still works.
    }
    if (_pending == null) {
      // A plain notification tap made while the app was closed cannot reach
      // the live channel, so the background isolate stored the target here.
      try {
        final prefs = await SharedPreferences.getInstance();
        final stored = prefs.getString(pendingRouteKey);
        if (stored != null) {
          await prefs.remove(pendingRouteKey);
          _set(stored);
        }
      } catch (_) {
        // Preferences unavailable (tests/web): ignore.
      }
    }
  }

  /// Queues an in-app route (e.g. from a foreground notification tap).
  void openRoute(String route) => _set(route);

  Future<void> _onCall(MethodCall call) async {
    if (call.method == 'openUri' && call.arguments is String) {
      _set(call.arguments as String);
    }
  }

  void _set(String uri) {
    _pending = uri;
    notifyListeners();
  }

  /// Consumes the pending URI and converts it to an in-app route.
  String? takeRoute() {
    final uri = _pending;
    _pending = null;
    return AppDeepLinks.toRoute(uri);
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }
}

/// Single bridge for the app's lifetime; the app root listens to it.
