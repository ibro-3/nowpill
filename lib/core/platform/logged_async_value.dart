import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'error_log.dart';

/// Error-logging accessors for [AsyncValue].
///
/// A provider error used to render as an empty list with no trace at all.
/// These keep the empty fallback (a retryable error state is still pending)
/// but leave the error in the diagnostics log, once per distinct error object.
extension LoggedAsyncValue<T> on AsyncValue<T> {
  /// The data value, or null. Records [AsyncError]s in [ErrorLog].
  T? get loggedValue {
    final err = error;
    if (hasError && err != null) {
      final known = ErrorLog.instance.entries.any(
        (e) => identical(e.error, err),
      );
      if (!known) {
        ErrorLog.instance.record(err, stackTrace ?? StackTrace.current);
      }
    }
    return value;
  }
}
