import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;
import 'package:nowpill/core/theme/app_identity.dart';
import 'package:nowpill/core/theme/app_surfaces.dart';
import 'package:nowpill/core/theme/app_theme.dart';
import 'package:nowpill/core/widgets/section_header.dart';

Widget _host(Widget child) => MaterialApp(
  home: M3ETheme(
    data: AppTheme.light(),
    child: Scaffold(body: child),
  ),
);

void main() {
  testWidgets('renders its label as the signature pill chip', (tester) async {
    await tester.pumpWidget(_host(const SectionHeader(label: 'Morning')));

    expect(find.text('Morning'), findsOneWidget);

    // The label is cropped by the expressive shape, never a plain rectangle.
    final shapes = tester
        .widgetList<M3EShapeContainer>(find.byType(M3EShapeContainer))
        .toList();
    expect(shapes, isNotEmpty);
    expect(
      shapes.every((shape) => shape.kind == AppIdentity.iconShape),
      isTrue,
    );

    // The chip's own corners come from the shared AppShape scale.
    final chip = tester.widget<Container>(
      find.byKey(const Key('section-header-chip')),
    );
    final decoration = chip.decoration! as BoxDecoration;
    expect(decoration.borderRadius, BorderRadius.circular(AppShape.pill));
  });

  testWidgets('renders the trailing widget after the label chip', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const SectionHeader(
          label: 'Morning',
          trailing: SizedBox(key: Key('trailing'), width: 24, height: 24),
        ),
      ),
    );

    expect(find.text('Morning'), findsOneWidget);
    expect(find.byKey(const Key('trailing')), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const Key('trailing'))).dx,
      greaterThan(tester.getTopLeft(find.text('Morning')).dx),
    );
  });

  testWidgets('omits the trailing slot when none is provided', (tester) async {
    await tester.pumpWidget(_host(const SectionHeader(label: 'Morning')));

    expect(find.byKey(const Key('trailing')), findsNothing);
  });

  testWidgets('exposes the row as a header to semantics', (tester) async {
    await tester.pumpWidget(_host(const SectionHeader(label: 'Morning')));

    expect(
      find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.header == true,
      ),
      findsOneWidget,
    );
  });

  testWidgets('fits a 320dp surface at 2x text without overflow', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 640)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      _host(
        const SectionHeader(
          label: 'Afternoon',
          trailing: SizedBox(key: Key('trailing'), width: 24, height: 24),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Afternoon'), findsOneWidget);
    expect(find.byKey(const Key('trailing')), findsOneWidget);
  });
}
