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

  /// Whole or decimal number with locale-specific grouping.
  static String number(num value, String locale) =>
      NumberFormat.decimalPattern(locale).format(value);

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
