import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show GlobalMaterialLocalizations, MaterialApp;
import 'package:nowpill/core/l10n/locale_week_start.dart';

void main() {
  Future<int> resolve(
    WidgetTester tester, {
    required bool? weekStartsOnMonday,
    Locale locale = const Locale('en', 'US'),
  }) async {
    late int result;
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('en', 'US'), Locale('es')],
        home: Builder(
          builder: (context) {
            result = firstWeekdayOf(
              context,
              weekStartsOnMonday: weekStartsOnMonday,
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    return result;
  }

  testWidgets('explicit preference wins over the locale', (tester) async {
    expect(
      await resolve(
        tester,
        weekStartsOnMonday: true,
        locale: const Locale('es'),
      ),
      DateTime.monday,
    );
    expect(await resolve(tester, weekStartsOnMonday: false), DateTime.sunday);
  });

  testWidgets('unset preference follows en_US (Sunday)', (tester) async {
    expect(await resolve(tester, weekStartsOnMonday: null), DateTime.sunday);
  });

  testWidgets('unset preference follows es (Monday)', (tester) async {
    expect(
      await resolve(
        tester,
        weekStartsOnMonday: null,
        locale: const Locale('es'),
      ),
      DateTime.monday,
    );
  });
}
