import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart' show initializeDateFormatting;
import 'package:material_ui/material_ui.dart'
    show GlobalMaterialLocalizations, MaterialApp;
import 'package:nowpill/core/format/app_format.dart';

void main() {
  setUpAll(() async {
    // Pure unit tests have no MaterialApp delegates to seed intl locale data.
    await initializeDateFormatting();
  });

  final date = DateTime(2026, 11, 29);

  group('date skeletons', () {
    test('fullDate puts the weekday and month in locale order', () {
      final en = AppFormat.fullDate(date, 'en');
      final es = AppFormat.fullDate(date, 'es');
      expect(en, contains('Sunday'));
      expect(en, contains('November'));
      expect(es, contains('domingo'));
      expect(es, contains('noviembre'));
    });

    test('monthDay and weekdayDay avoid hardcoded patterns', () {
      expect(AppFormat.monthDay(date, 'en'), 'Nov 29');
      expect(AppFormat.weekdayDay(date, 'en'), 'Sun, Nov 29');
      expect(AppFormat.monthDay(date, 'es'), contains('nov'));
    });

    test('date still uses the locale short form', () {
      expect(AppFormat.date(date, 'en'), 'Nov 29, 2026');
    });
  });

  group('timeOfDay', () {
    Future<String> format(WidgetTester tester, {required bool always24}) async {
      late String result;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en', 'US'),
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const [Locale('en', 'US')],
          home: MediaQuery(
            data: MediaQueryData(alwaysUse24HourFormat: always24),
            child: Builder(
              builder: (context) {
                result = AppFormat.timeOfDay(context, 540);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      return result;
    }

    testWidgets('uses 24-hour format when requested', (tester) async {
      expect(await format(tester, always24: true), '09:00');
    });

    testWidgets('uses 12-hour format otherwise', (tester) async {
      expect(await format(tester, always24: false), '9:00 AM');
    });
  });
}
