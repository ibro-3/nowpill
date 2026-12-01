import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

/// `M3EBottomSheet.showAdaptive` is what the task and habit editors use. It
/// must keep a list visible on wide windows by switching to a side sheet, and
/// stay a bottom sheet on phones.
void main() {
  Future<void> presentSheet(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    late BuildContext sheetContext;
    await tester.pumpWidget(
      MaterialApp(
        home: M3ETheme(
          data: M3EThemeData.light(),
          child: Builder(
            builder: (context) {
              sheetContext = context;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );

    unawaited(
      M3EBottomSheet.showAdaptive<void>(
        sheetContext,
        title: 'Details',
        builder: (_) => const Text('Sheet body'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sheet body'), findsOneWidget);
  }

  testWidgets('opens a side sheet at the 840dp breakpoint', (tester) async {
    await presentSheet(tester, const Size(900, 700));

    expect(find.byType(M3ESideSheet), findsOneWidget);
  });

  testWidgets('stays a bottom sheet below the 840dp breakpoint', (
    tester,
  ) async {
    await presentSheet(tester, const Size(420, 900));

    expect(find.byType(M3ESideSheet), findsNothing);
  });
}
