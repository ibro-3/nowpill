import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/features/habits/habit_icons.dart';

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
}
