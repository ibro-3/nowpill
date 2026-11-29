import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'English and Spanish ARBs have the same message keys and placeholders',
    () {
      final en = jsonDecode(
        File('lib/l10n/app_en.arb').readAsStringSync(),
      ) as Map<String, dynamic>;
      final es = jsonDecode(
        File('lib/l10n/app_es.arb').readAsStringSync(),
      ) as Map<String, dynamic>;

      final enKeys = en.keys.where((k) => !k.startsWith('@')).toSet();
      final esKeys = es.keys.where((k) => !k.startsWith('@')).toSet();
      expect(esKeys.difference(enKeys), isEmpty, reason: 'extra Spanish keys');
      expect(
        enKeys.difference(esKeys),
        isEmpty,
        reason: 'missing Spanish keys',
      );

      for (final key in enKeys) {
        final meta = en['@$key'] as Map<String, dynamic>?;
        final enPlaceholders =
            (meta?['placeholders'] as Map<String, dynamic>?)?.keys.toSet() ??
            <String>{};
        // Spanish omits most @metadata blocks: the template (English) is
        // authoritative for placeholder types under flutter gen-l10n. Verify
        // the translated message still uses every declared placeholder.
        for (final placeholder in enPlaceholders) {
          expect(
            (en[key] as String).contains('{$placeholder'),
            isTrue,
            reason: 'EN $key does not use $placeholder',
          );
          expect(
            (es[key] as String).contains('{$placeholder'),
            isTrue,
            reason: 'ES $key does not use $placeholder',
          );
        }
      }
    },
  );

  test('count messages use ICU plurals in both locales', () {
    final en = jsonDecode(
      File('lib/l10n/app_en.arb').readAsStringSync(),
    ) as Map<String, dynamic>;
    final es = jsonDecode(
      File('lib/l10n/app_es.arb').readAsStringSync(),
    ) as Map<String, dynamic>;
    for (final key in [
      'a11yStreak',
      'a11yTokens',
      'daysClean',
      'statsLastNDays',
      'insightDays',
      'insightRelapses',
    ]) {
      expect(en[key], contains('plural'), reason: 'EN $key is not pluralized');
      expect(es[key], contains('plural'), reason: 'ES $key is not pluralized');
    }
  });
}
