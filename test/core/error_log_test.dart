import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/core/platform/error_log.dart';

/// An error whose [toString] itself throws, to prove diagnostics never take
/// down the error path they are supposed to observe.
class _HostileError {
  @override
  String toString() => throw StateError('toString exploded');
}

void main() {
  group('ErrorLog', () {
    test('records an error together with its stack trace', () {
      final log = ErrorLog();
      final stack = StackTrace.fromString('#0 main (main.dart:1)');

      log.record(StateError('boom'), stack);

      expect(log.entries, hasLength(1));
      expect(log.entries.single.error, isA<StateError>());
      expect(log.entries.single.stack.toString(), contains('main.dart:1'));
    });

    test('keeps only the last 50 entries', () {
      final log = ErrorLog();

      for (var i = 0; i < 60; i++) {
        log.record(Exception('error $i'), StackTrace.current);
      }

      expect(log.entries, hasLength(50));
      expect(log.entries.first.error.toString(), 'Exception: error 10');
      expect(log.entries.last.error.toString(), 'Exception: error 59');
    });

    test('clear removes every entry', () {
      final log = ErrorLog()
        ..record(Exception('first'), StackTrace.current)
        ..record(Exception('second'), StackTrace.current);

      log.clear();

      expect(log.entries, isEmpty);
    });

    test('exportText includes a header, each error and each stack', () {
      final log = ErrorLog(clock: () => DateTime.utc(2026, 12, 10, 12));
      log.record(StateError('first failure'), StackTrace.fromString('#0 a'));
      log.record(Exception('second failure'), StackTrace.fromString('#1 b'));

      final text = log.exportText();

      expect(text, contains('NowPill diagnostics'));
      expect(text, contains('2026-12-10T12:00:00.000Z'));
      expect(text, contains('first failure'));
      expect(text, contains('#0 a'));
      expect(text, contains('second failure'));
      expect(text, contains('#1 b'));
    });

    test('never throws, even for errors whose toString throws', () {
      final log = ErrorLog();

      expect(
        () => log.record(_HostileError(), StackTrace.current),
        returnsNormally,
      );
      expect(log.exportText, returnsNormally);
      expect(log.exportText(), contains('_HostileError'));
    });

    test('entries is a read-only view of the buffer', () {
      final log = ErrorLog()..record(Exception('x'), StackTrace.current);

      expect(() => log.entries.clear(), throwsUnsupportedError);
    });
  });
}
