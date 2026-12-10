import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/router/app_router.dart';
import 'package:nowpill/core/widgets/app_shortcuts.dart';
import 'package:nowpill/l10n/generated/app_localizations.dart';

import '../helpers/test_localizations.dart';

/// Ctrl/Cmd+/ opens an M3E shortcuts dialog. It must stay usable at large
/// text sizes and in RTL, with a focusable close action — no overflow.
void main() {
  late GoRouter router;

  setUp(() {
    router = GoRouter(
      navigatorKey: appNavigatorKey,
      initialLocation: AppRoutes.today,
      routes: [
        GoRoute(
          path: AppRoutes.today,
          builder: (context, state) => const SizedBox.shrink(),
        ),
      ],
    );
  });

  tearDown(() => router.dispose());

  Future<void> boot(WidgetTester tester, {Locale? locale}) async {
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        locale: locale,
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        builder: (context, child) => Focus(
          autofocus: true,
          child: M3ETheme(
            data: M3EThemeData.light(),
            child: AppKeyboardShortcuts(
              router: router,
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> pressHelp(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('Ctrl+/ opens M3E help dialog', (tester) async {
    await boot(tester);
    await pressHelp(tester);

    expect(find.text('Keyboard shortcuts'), findsOneWidget);
    expect(find.widgetWithText(M3EButton, 'Close'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('stays unclipped at 2x text scale', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(() => tester.platformDispatcher.textScaleFactorTestValue = 1.0);

    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await boot(tester);
    await pressHelp(tester);

    // No RenderFlex overflow is thrown at large text sizes; close stays put.
    expect(find.widgetWithText(M3EButton, 'Close'), findsOneWidget);
  });

  testWidgets('renders right-to-left in Arabic', (tester) async {
    await boot(tester, locale: const Locale('ar'));
    await pressHelp(tester);

    final context = tester.element(find.byType(M3EDialog));
    final l10n = AppLocalizations.of(context);
    expect(Directionality.of(context), TextDirection.rtl);
    expect(find.text(l10n.shortcutsTitle), findsOneWidget);
    expect(find.widgetWithText(M3EButton, l10n.shortcutsClose), findsOneWidget);
  });
}
