import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/features/habits/habit_icons.dart';
import 'package:nowpill/l10n/generated/app_localizations.dart';

void main() {
  test('the curated icon set covers the new keys', () {
    final keys = kHabitIcons.map((i) => i.key).toSet();
    expect(
      keys,
      containsAll([
        'shower',
        'meds',
        'journal',
        'study',
        'language',
        'bike',
        'swim',
        'stretch',
        'cook',
        'tidy',
        'money',
        'pet',
        'work',
        'kindness',
        'coffee',
        'connect',
      ]),
    );
  });

  test('icon keys are unique and every key has a label case', () async {
    expect(
      kHabitIcons.map((i) => i.key).toSet(),
      hasLength(kHabitIcons.length),
    );

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    for (final icon in kHabitIcons) {
      // The switch falls back to the key itself, so a missing case shows up as
      // the label equalling the key.
      expect(
        habitIconLabel(l10n, icon.key),
        isNot(icon.key),
        reason: 'no label case for "${icon.key}"',
      );
    }
  });
}
