import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/layout/adaptive_sheet.dart';

/// The width check shared by the sheet bodies: side sheet at the M3
/// breakpoint, bottom sheet below it. Replaces the old test that only
/// asserted the package's own adaptive-sheet behavior.
void main() {
  Future<bool> wideAt(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late bool result;
    await tester.pumpWidget(
      MaterialApp(
        home: M3ETheme(
          data: M3EThemeData.light(),
          child: Builder(
            builder: (context) {
              result = isWideSheet(context);
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    return result;
  }

  testWidgets('is a side sheet at the breakpoint', (tester) async {
    final breakpoint = M3EThemeData
        .light()
        .bottomSheetTheme
        .adaptiveSideSheetBreakpoint;
    expect(await wideAt(tester, breakpoint), isTrue);
  });

  testWidgets('is a bottom sheet below the breakpoint', (tester) async {
    final breakpoint = M3EThemeData
        .light()
        .bottomSheetTheme
        .adaptiveSideSheetBreakpoint;
    expect(await wideAt(tester, breakpoint - 1), isFalse);
  });
}
