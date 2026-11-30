import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> read(String locale) =>
      jsonDecode(File('lib/l10n/app_$locale.arb').readAsStringSync())
          as Map<String, dynamic>;

  final en = read('en');
  final enKeys = en.keys.where((k) => !k.startsWith('@')).toSet();

  for (final locale in ['es', 'pt', 'ar']) {
    test('$locale ARB has the same message keys and placeholders as English', () {
      final arb = read(locale);
      final keys = arb.keys.where((k) => !k.startsWith('@')).toSet();

      expect(keys.difference(enKeys), isEmpty, reason: 'extra $locale keys');
      expect(enKeys.difference(keys), isEmpty, reason: 'missing $locale keys');

      for (final key in enKeys) {
        final meta = en['@$key'] as Map<String, dynamic>?;
        final placeholders =
            (meta?['placeholders'] as Map<String, dynamic>?)?.keys.toSet() ??
            <String>{};
        // Translated files omit most @metadata: English is authoritative for
        // placeholder types. Verify each message still uses every placeholder.
        for (final placeholder in placeholders) {
          expect(
            (arb[key] as String).contains('{$placeholder'),
            isTrue,
            reason: '$locale $key does not use $placeholder',
          );
        }
      }
    });
  }

  test('count messages use ICU plurals in every locale', () {
    for (final locale in ['en', 'es', 'pt', 'ar']) {
      final arb = read(locale);
      for (final key in [
        'a11yStreak',
        'a11yTokens',
        'daysClean',
        'statsLastNDays',
        'insightDays',
        'insightRelapses',
      ]) {
        expect(
          arb[key],
          contains('plural'),
          reason: '$locale $key is not pluralized',
        );
      }
    }
  });
}
