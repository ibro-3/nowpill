import 'package:flutter/widgets.dart' show BuildContext;
import 'package:material_ui/material_ui.dart' show MaterialLocalizations;

/// Resolves the first weekday for calendar-style views from the user's
/// preference and the active locale.
///
/// [weekStartsOnMonday] is tri-state: `true` forces Monday (ISO), `false`
/// forces Sunday, and `null` follows the locale. `MaterialLocalizations`
/// indexes weekdays with 0 = Sunday, while Dart's [DateTime.weekday] uses
/// 1 = Monday … 7 = Sunday; the two only coincide for Monday–Saturday.
int firstWeekdayOf(BuildContext context, {required bool? weekStartsOnMonday}) {
  final explicit = weekStartsOnMonday;
  if (explicit != null) return explicit ? DateTime.monday : DateTime.sunday;

  final index = MaterialLocalizations.of(context).firstDayOfWeekIndex;
  return index == 0 ? DateTime.sunday : index;
}
