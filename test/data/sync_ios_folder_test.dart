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
