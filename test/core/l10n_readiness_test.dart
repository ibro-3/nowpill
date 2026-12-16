import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> readJson(String path) =>
      jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

  test('shipped locales have no untranslated messages', () {
    final untranslated = readJson('lib/l10n/untranslated.json');
    expect(
      untranslated,
      isEmpty,
      reason:
          'Every ARB key must be translated in every shipped locale. '
          'See lib/l10n/untranslated.json after flutter gen-l10n.',
    );
  });

  test('new locales only fall back to English for baseline keys', () {
    final en = readJson('lib/l10n/app_en.arb');
    final baseline = jsonDecode(
      File('test/fixtures/pending_translations.json').readAsStringSync(),
    ) as Map<String, dynamic>;

    for (final locale in ['es', 'pt', 'ar']) {
      final arb = readJson('lib/l10n/app_$locale.arb');
      final pending = <String>{
        for (final entry in en.entries)
          if (!entry.key.startsWith('@') && arb[entry.key] == entry.value)
            entry.key,
      };
      final allowed = (baseline[locale]! as List<dynamic>)
          .cast<String>()
          .toSet();
      expect(
        pending.difference(allowed),
        isEmpty,
        reason:
            'An English fallback was added to $locale — translate it or '
            'update the pending baseline deliberately.',
      );
    }
  });

  test('new messages require a translator description', () {
    final en = readJson('lib/l10n/app_en.arb');
    final baseline = (jsonDecode(
      File('test/fixtures/l10n_missing_descriptions.json').readAsStringSync(),
    ) as List<dynamic>).cast<String>().toSet();

    final missing = <String>{
      for (final entry in en.entries)
        if (!entry.key.startsWith('@') &&
            (en['@${entry.key}'] == null ||
                (en['@${entry.key}']! as Map<String, dynamic>)['description'] ==
                    null))
          entry.key,
    };

    expect(
      missing.difference(baseline),
      isEmpty,
      reason:
          'Add @key.description for new messages so translators get '
          'context (or update the baseline deliberately).',
    );
  });
}
