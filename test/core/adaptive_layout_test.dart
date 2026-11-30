import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/core/layout/app_breakpoints.dart';
import 'package:nowpill/core/layout/content_pane.dart';
import 'package:nowpill/core/layout/responsive_list.dart';
import 'package:nowpill/core/layout/two_pane.dart';
import 'package:nowpill/core/layout/window_size_builder.dart';

void main() {
  testWidgets('AppContentPane caps and centres wide content', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: AppContentPane(child: Placeholder()),
      ),
    );

    final child = tester.getRect(find.byType(Placeholder));
    expect(child.width, 960);
    expect(child.center.dx, 700);
  });

  testWidgets('AppContentPane leaves compact content untouched', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: AppContentPane(child: Placeholder()),
      ),
    );

    expect(tester.getSize(find.byType(Placeholder)).width, 390);
  });

  testWidgets('AppTwoPane shows only the list on compact windows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: AppTwoPane(
          list: Placeholder(key: Key('list')),
          detail: Placeholder(key: Key('detail')),
        ),
      ),
    );

    expect(find.byKey(const Key('list')), findsOneWidget);
    expect(find.byKey(const Key('detail')), findsNothing);
  });

  testWidgets('AppTwoPane uses a 360dp list pane at expanded width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: AppTwoPane(
          list: Placeholder(key: Key('list')),
          detail: Placeholder(key: Key('detail')),
        ),
      ),
    );

    expect(tester.getSize(find.byKey(const Key('list'))).width, 360);
    expect(tester.getSize(find.byKey(const Key('detail'))).width, 716);
  });

  testWidgets('AppTwoPane can split a medium window 50/50 on request', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(700, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: AppTwoPane(
          allowMedium: true,
          list: Placeholder(key: Key('list')),
          detail: Placeholder(key: Key('detail')),
        ),
      ),
    );

    expect(tester.getSize(find.byKey(const Key('list'))).width, 338);
    expect(tester.getSize(find.byKey(const Key('detail'))).width, 338);
  });

  testWidgets(
    'AppTwoPane places the list pane on the trailing (right) edge in RTL',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.rtl,
          child: AppTwoPane(
            list: Placeholder(key: Key('list')),
            detail: Placeholder(key: Key('detail')),
          ),
        ),
      );

      expect(
        tester.getRect(find.byKey(const Key('list'))).left,
        greaterThan(tester.getRect(find.byKey(const Key('detail'))).left),
      );
    },
  );

  testWidgets('AppPaneMargin mirrors in RTL', (tester) async {
    tester.view.physicalSize = const Size(700, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.rtl,
        child: AppPaneMargin(child: Placeholder()),
      ),
    );

    final rect = tester.getRect(find.byType(Placeholder));
    // Symmetric margins look identical in both directions; assert the pane
    // stays inside the window with the M3 medium margin on either side.
    expect(rect.left, AppBreakpoints.regularMargin);
    expect(rect.right, 700 - AppBreakpoints.regularMargin);
  });

  testWidgets('AppPaneMargin follows the window class', (tester) async {
    tester.view.physicalSize = const Size(700, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: AppPaneMargin(child: Placeholder()),
      ),
    );

    // 700dp window minus two 24dp M3 medium margins.
    expect(
      tester.getSize(find.byType(Placeholder)).width,
      700 - 2 * AppBreakpoints.regularMargin,
    );
  });
  testWidgets('AppTwoPane accepts narrower list extents', (tester) async {
    tester.view.physicalSize = const Size(700, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: AppTwoPane(
          allowMedium: true,
          mediumListExtent: 220,
          wideListExtent: 260,
          list: Placeholder(key: Key('list')),
          detail: Placeholder(key: Key('detail')),
        ),
      ),
    );
    expect(tester.getSize(find.byKey(const Key('list'))).width, 220);

    tester.view.physicalSize = const Size(1100, 900);
    await tester.pump();
    await tester.pump();
    expect(tester.getSize(find.byKey(const Key('list'))).width, 260);
  });

  testWidgets('AppWindowBuilder uses parent width, not the window width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    AppWindowSize? seen;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: AppWindowBuilder(
              builder: (context, constraints, size) {
                seen = size;
                return const Placeholder();
              },
            ),
          ),
        ),
      ),
    );

    // The window is 1400dp wide, but the screen only gets 500dp.
    expect(seen, AppWindowSize.compact);
  });

  testWidgets('AppTwoPane drag handle resizes the list pane', (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: AppTwoPane(
          resizable: true,
          resizeLabel: 'Resize panes',
          list: Placeholder(key: Key('list')),
          detail: Placeholder(key: Key('detail')),
        ),
      ),
    );
    expect(tester.getSize(find.byKey(const Key('list'))).width, 360);

    await tester.drag(
      find.byKey(const Key('pane-resize-handle')),
      const Offset(80, 0),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(tester.getSize(find.byKey(const Key('list'))).width, 440);
  });

  testWidgets('AppResponsiveList grows grid cells at 2x text', (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: AppResponsiveList(
            itemCount: 1,
            itemBuilder: (_, _) => const SizedBox(),
          ),
        ),
      ),
    );

    final grid = tester.widget<GridView>(find.byType(GridView));
    final delegate =
        grid.gridDelegate as SliverGridDelegateWithMaxCrossAxisExtent;
    expect(delegate.mainAxisExtent, 240);
  });
}
