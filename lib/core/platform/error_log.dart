/// One captured error, kept in memory until the buffer clears or drops it.
class ErrorLogEntry {
  const ErrorLogEntry({
    required this.error,
    required this.stack,
    required this.timestamp,
  });

  /// The error object as caught. Formatting happens lazily at export time so
  /// a hostile [toString] can never break the handler that recorded it.
  final Object error;

  /// The stack trace that accompanied [error].
  final StackTrace stack;

  /// When the error was recorded (local device clock).
  final DateTime timestamp;
}

/// A bounded, in-memory ring buffer of the most recent uncaught errors.
///
/// Purely local diagnostics: nothing is persisted and nothing is ever sent
/// anywhere. The app installs it behind Flutter's error handler and the
/// platform dispatcher's error callback; Settings exposes the contents for a
/// manual export through the share sheet. Keeping the last [capacity] entries
/// means a long session cannot grow memory without bound.
///
/// Every method is defensive: diagnostics must never throw while handling an
/// error, so formatting failures fall back to the type name instead.
class ErrorLog {
  ErrorLog({this.capacity = 50, DateTime Function()? clock})
    : assert(capacity > 0, 'the log must keep at least one entry'),
      _clock = clock ?? DateTime.now;

  /// The process-wide log the error handlers and Settings share.
  static final ErrorLog instance = ErrorLog();

  /// Maximum number of entries kept; older ones are dropped first.
  final int capacity;

  final DateTime Function() _clock;
  final List<ErrorLogEntry> _entries = [];

  /// The captured entries, oldest first, as a read-only view.
  List<ErrorLogEntry> get entries => List.unmodifiable(_entries);

  /// Whether nothing has been captured (or everything was cleared).
  bool get isEmpty => _entries.isEmpty;

  /// Captures [error] and [stack], dropping the oldest entry when full.
  ///
  /// Never throws: if even the clock or the list fails, the error is ignored
  /// rather than masking the original failure.
  void record(Object error, StackTrace stack) {
    try {
      _entries.add(
        ErrorLogEntry(error: error, stack: stack, timestamp: _clock()),
      );
      if (_entries.length > capacity) {
        _entries.removeRange(0, _entries.length - capacity);
      }
    } catch (_) {
      // Diagnostics must never become the failure they observe.
    }
  }

  /// Drops every captured entry.
  void clear() {
    _entries.clear();
  }

  /// Renders the buffer as plain text for a bug report or share sheet.
  ///
  /// Always returns a string: unreadable errors or stacks are replaced by
  /// their type name instead of throwing.
  String exportText() {
    final buffer = StringBuffer('NowPill diagnostics\n');
    try {
      buffer.writeln('Exported: ${_clock().toIso8601String()}');
      buffer.writeln('Entries: ${_entries.length}');
      for (var i = 0; i < _entries.length; i++) {
        final entry = _entries[i];
        buffer.writeln();
        buffer.writeln('#${i + 1} ${entry.timestamp.toIso8601String()}');
        buffer.writeln('Error: ${_safeToString(entry.error)}');
        buffer.writeln(_safeToString(entry.stack).trimRight());
      }
    } catch (_) {
      buffer.writeln('(the diagnostics log could not be fully rendered)');
    }
    return buffer.toString();
  }

  static String _safeToString(Object? value) {
    try {
      return value.toString();
    } catch (_) {
      return value.runtimeType.toString();
    }
  }
}
