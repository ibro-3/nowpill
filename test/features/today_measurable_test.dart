import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/format/app_format.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/features/today/selected_day.dart';
import 'package:nowpill/features/today/today_screen.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// Measurable habits on the Today dashboard: one amount pill logs units
/// (UI-only progress), a long-press opens the exact-amount sheet, and only
/// 100% of the goal counts as done.
void main() {
  late AppDatabase db;
  late HabitRepository habits;

  setUp(() {
    db = createTestDatabase();
    habits = HabitRepository(db);
  });

  Widget wrap({
    Locale locale = const Locale('en'),
    TextScaler textScaler = TextScaler.noScaling,
  }) {
    return ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        locale: locale,
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: child!,
        ),
        home: M3ETheme(data: M3EThemeData.light(), child: const TodayScreen()),
      ),
    );
  }

  Future<void> pumpScreen(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    TextScaler textScaler = TextScaler.noScaling,
    Size size = const Size(420, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(locale: locale, textScaler: textScaler));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    // Explicit pumps: the dashboard has ongoing motion, so pumpAndSettle
    // never settles. The M3E sheet rides a spring in from the bottom edge and
    // is only hittable once that spring is done.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();
  }

  test('the amount formatter drops a trailing .0', () {
    expect(formatAmount(3.0), '3');
    expect(formatAmount(2.5), '2.5');
  });

  testWidgets('tapping the pill adds one and long-press opens the sheet', (
    tester,
  ) async {
    final id = await habits.create(
      name: 'Water',
      color: 0xFF00B4D8,
      targetAmount: 8,
    );
    await pumpScreen(tester);
    await tester.tap(find.byKey(ValueKey('amount-pill-$id')));
    await settle(tester);
    expect(find.text('1 / 8'), findsOneWidget);
    await tester.longPress(find.byKey(ValueKey('amount-pill-$id')));
    await settle(tester);
    expect(find.byKey(const ValueKey('amount-entry-field')), findsOneWidget);

    await cleanup(tester);
  });

  testWidgets('the phone sheet names the habit in its body', (tester) async {
    final id = await habits.create(
      name: 'Water',
      color: 0xFF00B4D8,
      targetAmount: 8,
    );
    await pumpScreen(tester);
    await tester.longPress(find.byKey(ValueKey('amount-pill-$id')));
    await settle(tester);
    // A phone sheet has no title (only the side sheet paints it), so the body
    // must name the habit.
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('amount-entry-habit')))
          .data,
      'Water',
    );

    await cleanup(tester);
  });

  testWidgets('the sheet sets an exact amount and 0 clears it', (tester) async {
    final id = await habits.create(
      name: 'Water',
      color: 0xFF00B4D8,
      targetAmount: 8,
    );
    await habits.checkIn(id, formatDate(DateTime.now()), amount: 3);
    await pumpScreen(tester);
    await tester.longPress(find.byKey(ValueKey('amount-pill-$id')));
    await settle(tester);
    await tester.enterText(
      find.byKey(const ValueKey('amount-entry-field')),
      '5',
    );
    await tester.tap(find.byKey(const ValueKey('amount-entry-save')));
    await settle(tester);
    expect((await habits.getCheckins(id)).single.amount, 5);
    await tester.longPress(find.byKey(ValueKey('amount-pill-$id')));
    await settle(tester);
    await tester.enterText(
      find.byKey(const ValueKey('amount-entry-field')),
      '0',
    );
    await tester.tap(find.byKey(const ValueKey('amount-entry-save')));
    await settle(tester);
    expect(await habits.getCheckins(id), isEmpty);

    await cleanup(tester);
  });

  testWidgets('the sheet steppers adjust the amount and clamp at ten goals', (
    tester,
  ) async {
    final id = await habits.create(
      name: 'Water',
      color: 0xFF00B4D8,
      targetAmount: 2,
    );
    await pumpScreen(tester);
    await tester.longPress(find.byKey(ValueKey('amount-pill-$id')));
    await settle(tester);
    String field() => tester
        .widget<TextField>(find.byKey(const ValueKey('amount-entry-field')))
        .controller!
        .text;
    expect(field(), '0');
    await tester.tap(find.byKey(const ValueKey('amount-entry-plus')));
    await tester.pump();
    expect(field(), '1');
    await tester.tap(find.byKey(const ValueKey('amount-entry-plus')));
    await tester.pump();
    expect(field(), '2');
    await tester.tap(find.byKey(const ValueKey('amount-entry-minus')));
    await tester.pump();
    expect(field(), '1');
    // Ten goals is the ceiling: 20 for a target of 2.
    await tester.enterText(
      find.byKey(const ValueKey('amount-entry-field')),
      '20',
    );
    await tester.tap(find.byKey(const ValueKey('amount-entry-plus')));
    await tester.pump();
    expect(field(), '20');

    await cleanup(tester);
  });

  testWidgets('the sheet clamps saves to ten goals and invalid input is 0', (
    tester,
  ) async {
    final id = await habits.create(
      name: 'Water',
      color: 0xFF00B4D8,
      targetAmount: 2,
    );
    await pumpScreen(tester);
    await tester.longPress(find.byKey(ValueKey('amount-pill-$id')));
    await settle(tester);
    await tester.enterText(
      find.byKey(const ValueKey('amount-entry-field')),
      '999',
    );
    await tester.tap(find.byKey(const ValueKey('amount-entry-save')));
    await settle(tester);
    expect((await habits.getCheckins(id)).single.amount, 20);

    await tester.longPress(find.byKey(ValueKey('amount-pill-$id')));
    await settle(tester);
    await tester.enterText(
      find.byKey(const ValueKey('amount-entry-field')),
      '..',
    );
    await tester.tap(find.byKey(const ValueKey('amount-entry-save')));
    await settle(tester);
    expect(await habits.getCheckins(id), isEmpty);

    await cleanup(tester);
  });

  testWidgets(
    'the pill exposes tap, edit and remove actions to screen readers',
    (tester) async {
      final id = await habits.create(
        name: 'Water',
        color: 0xFF00B4D8,
        targetAmount: 8,
      );
      await pumpScreen(tester);
      final data = tester
          .getSemantics(find.byKey(ValueKey('amount-pill-$id')))
          .getSemanticsData();
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      final actions = [
        for (final actionId in data.customSemanticsActionIds ?? const <int>[])
          CustomSemanticsAction.getAction(actionId)?.label,
      ];
      expect(
        actions,
        containsAll(<String>['Edit amount', 'Remove one for Water']),
      );

      await cleanup(tester);
    },
  );

  testWidgets('reaching the target completes the habit; the pill clears it', (
    tester,
  ) async {
    final id = await habits.create(
      name: 'Water',
      color: 0xFF00B4D8,
      targetAmount: 2,
    );
    await pumpScreen(tester);
    await tester.tap(find.byKey(ValueKey('amount-pill-$id')));
    await settle(tester);
    await tester.tap(find.byKey(ValueKey('amount-pill-$id')));
    await settle(tester);
    expect((await habits.getCheckins(id)).single.amount, 2);
    expect(find.bySemanticsLabel('Clear the goal for Water'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('amount-pill-$id')));
    await settle(tester);
    expect(await habits.getCheckins(id), isEmpty);

    await cleanup(tester);
  });

  testWidgets('the pill meets the 48dp touch target', (tester) async {
    final id = await habits.create(
      name: 'Water',
      color: 0xFF00B4D8,
      targetAmount: 8,
    );
    await pumpScreen(tester);
    final box = tester.renderObject<RenderBox>(
      find.byKey(ValueKey('amount-pill-$id')),
    );
    expect(box.size.height, greaterThanOrEqualTo(48));

    await cleanup(tester);
  });

  testWidgets('the pill and entry sheet render at 2x text', (tester) async {
    final id = await habits.create(
      name: 'Water',
      color: 0xFF00B4D8,
      targetAmount: 8,
    );
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(() => tester.platformDispatcher.textScaleFactorTestValue = 1.0);
    tester.view.physicalSize = const Size(420, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);

    await tester.longPress(find.byKey(ValueKey('amount-pill-$id')));
    await settle(tester);
    expect(find.byKey(const ValueKey('amount-entry-field')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await cleanup(tester);
  });

  testWidgets('browsing another day shows progress text without the pill', (
    tester,
  ) async {
    final id = await habits.create(
      name: 'Water',
      color: 0xFF00B4D8,
      targetAmount: 8,
    );
    await habits.checkIn(
      id,
      formatDate(DateTime.now().subtract(const Duration(days: 1))),
      amount: 3,
    );
    await pumpScreen(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TodayScreen)),
    );
    container
        .read(selectedDayProvider.notifier)
        .select(DateTime.now().subtract(const Duration(days: 1)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Progress text stays; the pill is a control.
    expect(find.text('3 / 8'), findsOneWidget);
    expect(find.byKey(ValueKey('amount-pill-$id')), findsNothing);

    await cleanup(tester);
  });

  testWidgets(
    'timed measurable tile at 320dp / 2x text / RTL does not overflow and '
    'keeps the timer and amount pill tappable at >=48dp',
    (tester) async {
      final id = await habits.create(
        name: 'Water',
        color: 0xFF00B4D8,
        targetAmount: 8,
        timed: true,
      );
      await habits.checkIn(id, formatDate(DateTime.now()), amount: 1);
      await pumpScreen(
        tester,
        locale: const Locale('ar'),
        textScaler: const TextScaler.linear(2.0),
        size: const Size(320, 1200),
      );

      expect(tester.takeException(), isNull, reason: 'overflow at 320dp/2x');
      expect(find.text('Water'), findsWidgets);
      final pill = find.byKey(ValueKey('amount-pill-$id'));
      expect(pill, findsOneWidget);
      final size = tester.getSize(pill);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));

      // A timed habit adds the focus-timer affordance next to the pill: it
      // must survive the same narrow / large-text / RTL layout at 48dp.
      final timer = find.byKey(ValueKey('habit-timer-$id'));
      expect(timer, findsOneWidget);
      final timerSize = tester.getSize(timer);
      expect(timerSize.width, greaterThanOrEqualTo(48));
      expect(timerSize.height, greaterThanOrEqualTo(48));

      // The pill stays tappable in the narrow / large-text / RTL layout.
      await tester.ensureVisible(pill);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(pill);
      await settle(tester);
      expect((await habits.getCheckins(id)).single.amount, 2);
      expect(tester.takeException(), isNull);

      await cleanup(tester);
    },
  );
}
