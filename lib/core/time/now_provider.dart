import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The current local time, re-emitted at every local midnight.
///
/// Cached providers that read [DateTime.now] once would keep yesterday's
/// value after midnight; watching this provider makes them recompute on the
/// day boundary. Tests override it with a fixed time.
final nowProvider = Provider<DateTime>((ref) {
  final now = DateTime.now();
  final nextMidnight = DateTime(now.year, now.month, now.day + 1);
  final timer = Timer(nextMidnight.difference(now), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return now;
});
