import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Brightness;
import 'package:nowpill/core/theme/app_surfaces.dart';
import 'package:nowpill/core/theme/app_theme.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/habit_templates.dart';
import 'package:nowpill/domain/schedule.dart';
import 'package:nowpill/features/habits/habit_icons.dart';

/// The template catalogue must stay honest: every entry has to survive the
/// round-trip through the habit editor (Task 9: all five schedule types,
/// with interval/monthly steppers persisting their fields), reference a
/// real icon and palette color, and clear the same 3:1 fill contrast rule
/// as in-app habit colors.
void main() {
  test('every template builds a valid schedule and has unique id/nameKey', () {
    final ids = <String>{};
    final nameKeys = <String>{};
    final iconKeys = kHabitIcons.map((h) => h.key).toSet();

    for (final t in kHabitTemplates) {
      expect(ids.add(t.id), isTrue, reason: 'duplicate template id ${t.id}');
      expect(
        nameKeys.add(t.nameKey),
        isTrue,
        reason: 'duplicate template nameKey ${t.nameKey}',
      );
      expect(
        iconKeys.contains(t.iconKey),
        isTrue,
        reason: '${t.id} references unknown icon ${t.iconKey}',
      );
      expect(
        t.colorRole,
        inInclusiveRange(0, kHabitColors.length - 1),
        reason: '${t.id} colorRole ${t.colorRole} outside the habit palette',
      );

      final schedule = scheduleFromFields(
        type: t.scheduleType,
        weekdays: t.weekdays,
        targetPerWeek: t.targetPerWeek,
        intervalDays: t.intervalDays,
        targetPerMonth: t.targetPerMonth,
      );
      expect(schedule.type, t.scheduleType, reason: t.id);
      switch (t.scheduleType) {
        case HabitScheduleType.daily:
          expect(schedule.weekdays, isEmpty, reason: t.id);
          break;
        case HabitScheduleType.weekdays:
          expect(t.weekdays, isNotEmpty, reason: '${t.id} needs weekdays');
          expect(schedule.weekdays.toSet(), hasLength(t.weekdays!.length));
          for (final d in schedule.weekdays) {
            expect(d, inInclusiveRange(1, 7), reason: '${t.id} weekday $d');
          }
          break;
        case HabitScheduleType.weeklyTarget:
          expect(
            t.targetPerWeek,
            inInclusiveRange(1, 7),
            reason: '${t.id} targetPerWeek',
          );
          expect(schedule.targetPerWeek, t.targetPerWeek, reason: t.id);
          break;
        case HabitScheduleType.everyNDays:
          // The editor persists intervalDays (stepper range 2–14).
          expect(
            t.intervalDays,
            inInclusiveRange(2, 14),
            reason: '${t.id} intervalDays',
          );
          expect(schedule.intervalDays, t.intervalDays, reason: t.id);
          break;
        case HabitScheduleType.monthlyTarget:
          // The editor persists targetPerMonth (stepper range 1–31).
          expect(
            t.targetPerMonth,
            inInclusiveRange(1, 31),
            reason: '${t.id} targetPerMonth',
          );
          expect(schedule.targetPerMonth, t.targetPerMonth, reason: t.id);
          break;
      }
      // Non-matching interval/monthly fields stay null: the editor drops
      // them on save, so no template may rely on them silently degrading.
      if (t.scheduleType != HabitScheduleType.everyNDays) {
        expect(t.intervalDays, isNull, reason: '${t.id} intervalDays');
      }
      if (t.scheduleType != HabitScheduleType.monthlyTarget) {
        expect(t.targetPerMonth, isNull, reason: '${t.id} targetPerMonth');
      }

      if (t.kind == HabitKind.quit) {
        expect(t.targetAmount, isNull, reason: '${t.id} quit targetAmount');
      } else if (t.targetAmount != null) {
        expect(t.targetAmount, greaterThan(0), reason: '${t.id} target');
      }
    }
  });

  test('catalogue spans at least 12 templates across all five categories', () {
    expect(kHabitTemplates.length, greaterThanOrEqualTo(12));
    final byCategory = <String, int>{};
    for (final t in kHabitTemplates) {
      byCategory[t.categoryKey] = (byCategory[t.categoryKey] ?? 0) + 1;
    }
    for (final category in ['health', 'mind', 'work', 'home', 'quit']) {
      expect(
        byCategory[category] ?? 0,
        greaterThanOrEqualTo(2),
        reason: category,
      );
    }
  });

  test('the first three Health templates are Drink water / Move / Read', () {
    final firstThree = kHabitTemplates.take(3).toList();
    expect(firstThree.map((t) => t.id), ['water', 'move', 'read']);
    expect(firstThree.map((t) => t.categoryKey), everyElement('health'));
    expect(firstThree.map((t) => t.nameKey), [
      'starterWater',
      'starterMove',
      'starterRead',
    ]);
  });

  test('every template color clears the 3:1 AppSurfaces.fill rule', () {
    for (final (name, brightness) in [
      ('light', Brightness.light),
      ('dark', Brightness.dark),
    ]) {
      final scheme =
          (brightness == Brightness.dark ? AppTheme.dark() : AppTheme.light())
              .colorScheme;
      for (final t in kHabitTemplates) {
        final accent = Color(kHabitColors[t.colorRole]);
        final fill = AppSurfaces.fill(scheme, accent);
        expect(
          AppSurfaces.contrast(fill, scheme.surfaceContainerHighest),
          greaterThanOrEqualTo(3),
          reason: '${t.id} fill in $name theme',
        );
      }
    }
  });
}
