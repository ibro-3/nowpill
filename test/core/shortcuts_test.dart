import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/router/app_router.dart';
import 'package:nowpill/core/widgets/app_shortcuts.dart';

void main() {
  late GoRouter router;

  setUp(() {
    router = GoRouter(
      initialLocation: AppRoutes.today,
      routes: [
        for (final path in [
          AppRoutes.today,
          AppRoutes.tasks,
          AppRoutes.habits,
          AppRoutes.stats,
          AppRoutes.chat,
        ])
          GoRoute(path: path, builder: (context, state) => Text(path)),
      ],
    );
  });

  tearDown(() => router.dispose());

  Future<void> boot(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => Focus(
          autofocus: true,
          child: AppKeyboardShortcuts(
            router: router,
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('Ctrl+2 selects the Tasks tab', (tester) async {
    await boot(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pump();
    await tester.pump();

    expect(router.routeInformationProvider.value.uri.path, AppRoutes.tasks);
    expect(find.text(AppRoutes.tasks), findsOneWidget);
  });

  testWidgets('g then h jumps to the Habits tab', (tester) async {
    await boot(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
    await tester.pump();
    await tester.pump();

    expect(router.routeInformationProvider.value.uri.path, AppRoutes.habits);
    expect(find.text(AppRoutes.habits), findsOneWidget);
  });
}
