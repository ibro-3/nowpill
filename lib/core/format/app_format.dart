import 'package:intl/intl.dart';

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
}
