import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/widgets/app_option_picker.dart';

import '../helpers/test_localizations.dart';

void main() {
  Widget wrap(Widget child, {TextDirection direction = TextDirection.ltr}) {
    return MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: Directionality(
        textDirection: direction,
        child: M3ETheme(
          data: M3EThemeData.light(),
          child: Scaffold(body: child),
        ),
      ),
    );
  }

  Widget host(void Function(BuildContext) open) => wrap(
    Builder(
      builder: (context) => M3EButton.filled(
        onPressed: () => open(context),
        child: const Text('Open'),
      ),
    ),
  );

  M3EListItem rowWithText(WidgetTester tester, String text) =>
      tester.widget<M3EListItem>(find.widgetWithText(M3EListItem, text));

  testWidgets('shows every option and marks the selected one', (tester) async {
    await tester.pumpWidget(
      host(
        (context) => unawaited(
          showAppOptionPicker<String>(
            context,
            title: 'Theme',
            options: const ['system', 'light', 'dark'],
            selected: 'light',
            labelOf: (option) => option,
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));

    expect(find.text('system'), findsOneWidget);
    expect(find.text('light'), findsOneWidget);
    expect(find.text('dark'), findsOneWidget);
    expect(rowWithText(tester, 'light').selected, isTrue);
    expect(rowWithText(tester, 'system').selected, isFalse);
    // Selected is visual only in M3EListItem, so the check carries meaning too.
    expect(
      find.descendant(
        of: find.widgetWithText(M3EListItem, 'light'),
        matching: find.byIcon(M3EIcons.check),
      ),
      findsOneWidget,
    );
  });

  testWidgets('tapping an option returns it', (tester) async {
    Future<String?>? result;
    await tester.pumpWidget(
      host((context) {
        result = showAppOptionPicker<String>(
          context,
          title: 'Theme',
          options: const ['system', 'light', 'dark'],
          selected: 'system',
          labelOf: (option) => option,
        );
      }),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));
    // The hit lands on the card's ink, not the M3EListItem render box.
    await tester.tap(
      find.widgetWithText(M3EListItem, 'dark'),
      warnIfMissed: false,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));

    String? picked;
    unawaited(result?.then((value) => picked = value));
    await tester.pump();
    expect(picked, 'dark');
  });

  testWidgets('a preview picker stays open, previews and confirms', (
    tester,
  ) async {
    Future<String?>? result;
    await tester.pumpWidget(
      host((context) {
        result = showAppOptionPicker<String>(
          context,
          title: 'Theme',
          options: const ['system', 'light', 'dark'],
          selected: 'system',
          labelOf: (option) => option,
          previewOf: (option) => Text('preview-$option'),
        );
      }),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // The hit lands on the card's ink, not the M3EListItem render box.
    await tester.tap(
      find.widgetWithText(M3EListItem, 'dark'),
      warnIfMissed: false,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(rowWithText(tester, 'dark').selected, isTrue);
    expect(find.text('preview-dark'), findsOneWidget);
    expect(find.byType(M3EFullScreenDialog), findsOneWidget);

    await tester.tap(find.text('Done'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));

    String? picked;
    unawaited(result?.then((value) => picked = value));
    await tester.pump();
    expect(picked, 'dark');
  });

  testWidgets('dismissing returns null', (tester) async {
    Future<String?>? result;
    await tester.pumpWidget(
      host((context) {
        result = showAppOptionPicker<String>(
          context,
          title: 'Theme',
          options: const ['system', 'light', 'dark'],
          selected: 'system',
          labelOf: (option) => option,
        );
      }),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));

    Navigator.of(tester.element(find.byType(M3EFullScreenDialog))).pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));

    String? picked = 'unset';
    unawaited(result?.then((value) => picked = value));
    await tester.pump();
    expect(picked, isNull);
  });

  testWidgets('an empty option list renders no rows and no crash', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        (context) => unawaited(
          showAppOptionPicker<String>(
            context,
            title: 'Theme',
            options: const <String>[],
            selected: '',
            labelOf: (option) => option,
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));

    expect(find.byType(M3EListItem), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('announces the selected option', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      host(
        (context) => unawaited(
          showAppOptionPicker<String>(
            context,
            title: 'Theme',
            options: const ['system', 'light', 'dark'],
            selected: 'light',
            labelOf: (option) => option,
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.bySemanticsLabel(RegExp('light.*Selected')), findsWidgets);
    expect(find.bySemanticsLabel(RegExp(r'^dark$')), findsWidgets);

    semantics.dispose();
  });

  testWidgets('survives 2x text, RTL and a long label', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => M3EButton.filled(
            onPressed: () => unawaited(
              showAppOptionPicker<String>(
                context,
                title: 'Theme',
                options: const [
                  'A very long option label that must wrap or ellipsize',
                  'Short',
                ],
                selected: 'Short',
                labelOf: (option) => option,
              ),
            ),
            child: const Text('Open'),
          ),
        ),
        direction: TextDirection.rtl,
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));

    expect(tester.takeException(), isNull);
  });
}
