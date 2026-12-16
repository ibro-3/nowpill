import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart'
    show BuildContext, MaterialLocalizations, MediaQuery, TimeOfDay;

/// A measurable amount without a trailing ".0" (e.g. 3.0 → "3", 2.5 → "2.5").
String formatAmount(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toString();

/// Locale-aware formatting for values that are not already covered by an ARB
/// message. Callers pass `Localizations.localeOf(context).toLanguageTag()` so
/// grouping separators and percent symbols follow the active locale.
abstract final class AppFormat {
  const AppFormat._();

  /// Percentage from a 0–1 fraction (e.g. 0.42 → "42%" or "42 %").
  static String percentFromFraction(num fraction, String locale) =>
      NumberFormat.percentPattern(locale).format(fraction);

  /// Percentage from a whole-number value (e.g. 42 → "42%").
  static String percent(num wholePercent, String locale) =>
      percentFromFraction(wholePercent / 100, locale);

  /// Date in the locale's short form (e.g. "28 Nov 2026").
  static String date(DateTime value, String locale) =>
      DateFormat.yMMMd(locale).format(value);

  /// Full date with weekday (e.g. "Saturday, November 29"). Uses an intl
  /// skeleton so month/day order and punctuation follow the locale.
  static String fullDate(DateTime value, String locale) =>
      DateFormat.MMMMEEEEd(locale).format(value);

  /// Month and day in the locale's order (e.g. "Nov 29").
  static String monthDay(DateTime value, String locale) =>
      DateFormat.MMMd(locale).format(value);

  /// Abbreviated weekday and day in the locale's order (e.g. "Sat 29").
  static String weekdayDay(DateTime value, String locale) =>
      DateFormat.MMMEd(locale).format(value);

  /// Abbreviated weekday alone (e.g. "Sat").
  static String weekday(DateTime value, String locale) =>
      DateFormat.E(locale).format(value);

  /// Month and year (e.g. "November 2026").
  static String monthYear(DateTime value, String locale) =>
      DateFormat.yMMMM(locale).format(value);

  /// Full month, day and year in the locale's order (e.g. "November 29, 2026").
  static String monthDayYear(DateTime value, String locale) =>
      DateFormat.yMMMMd(locale).format(value);

  /// Short date and time (e.g. "28 Nov 2026 14:05").
  static String dateTime(DateTime value, String locale) =>
      DateFormat.yMMMd(locale).add_jm().format(value);

  /// Time of day from a [DateTime] (e.g. "14:05" or "2:05 PM").
  static String time(DateTime value, String locale) =>
      DateFormat.jm(locale).format(value);

  /// Time of day from minutes since midnight, using the locale's 12/24-hour
  /// convention and the platform's "always use 24-hour format" setting.
  static String timeOfDay(BuildContext context, int minutes) {
    final time = TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);
    return MaterialLocalizations.of(context).formatTimeOfDay(
      time,
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
  }
}
