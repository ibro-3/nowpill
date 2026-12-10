import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/features/settings/help_sheet.dart';
import 'package:nowpill/features/settings/settings_screen.dart';
import 'package:nowpill/features/settings/whats_new_sheet.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// The one-time announcement and the offline help center.
///
/// Version gating is driven through the public `maybeShow` entry point with
/// package_info_plus mocked (its platform I/O never completes under the test
/// fake clock); the seen marker lives in shared preferences.
void main() {
  void mockVersion(String version) {
    PackageInfo.setMockInitialValues(
      appName: 'NowPill',
      packageName: 'app.nowpill',
      version: version,
      buildNumber: '25',
      buildSignature: '',
    );
  }

  Widget app(Widget child, {List<Override> overrides = const []}) {
    return ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: M3ETheme(data: M3EThemeData.light(), child: child),
      ),
    );
  }

  Future<void> pumpOpener(
    WidgetTester tester, {
    required Future<void> Function(BuildContext) onOpen,
    Size size = const Size(420, 900),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: M3EButton(
                    key: const ValueKey('open'),
                    onPressed: () => onOpen(context),
                    label: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> tapOpen(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('open')));
    await tester.pumpAndSettle();
  }

  group("what's new", () {
    testWidgets('an empty version never opens or records the sheet', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      mockVersion('');
      await pumpOpener(tester, onOpen: WhatsNewSheet.maybeShow);
      await tapOpen(tester);

      expect(
        find.text('A warmer look and voice across the whole app.'),
        findsNothing,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(kWhatsNewSeenVersionKey), isNull);
    });

    testWidgets('shows once per version, then never again', (tester) async {
      SharedPreferences.setMockInitialValues({});
      mockVersion('1.0.0');
      await pumpOpener(tester, onOpen: WhatsNewSheet.maybeShow);
      await tapOpen(tester);

      expect(
        find.text('A warmer look and voice across the whole app.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(
        find.text('A warmer look and voice across the whole app.'),
        findsNothing,
      );

      // Same version again: already seen, nothing opens.
      await tapOpen(tester);
      expect(
        find.text('A warmer look and voice across the whole app.'),
        findsNothing,
      );

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(kWhatsNewSeenVersionKey), '1.0.0');
    });

    testWidgets('a newer version announces itself again', (tester) async {
      SharedPreferences.setMockInitialValues({
        kWhatsNewSeenVersionKey: '1.0.0',
      });
      mockVersion('1.1.0');
      await pumpOpener(tester, onOpen: WhatsNewSheet.maybeShow);
      await tapOpen(tester);

      expect(
        find.text('A warmer look and voice across the whole app.'),
        findsOneWidget,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(kWhatsNewSeenVersionKey), '1.1.0');
    });

    testWidgets('320dp and 2x text does not overflow', (tester) async {
      SharedPreferences.setMockInitialValues({});
      mockVersion('1.0.0');
      await pumpOpener(
        tester,
        size: const Size(320, 800),
        textScale: 2,
        onOpen: WhatsNewSheet.maybeShow,
      );
      await tapOpen(tester);

      expect(tester.takeException(), isNull);
    });
  });

  group('help', () {
    testWidgets('lists every FAQ topic', (tester) async {
      await pumpOpener(
        tester,
        size: const Size(420, 1600),
        onOpen: HelpSheet.show,
      );
      await tapOpen(tester);

      for (final topic in [
        'Check-in',
        'Streak freezes',
        'Vacation',
        'Sync',
        'Backup',
        'Home screen widgets',
      ]) {
        expect(find.text(topic), findsOneWidget, reason: topic);
      }
      expect(find.textContaining('Tap a habit on Today'), findsOneWidget);
    });

    testWidgets('320dp and 2x text does not overflow', (tester) async {
      await pumpOpener(
        tester,
        size: const Size(320, 800),
        textScale: 2,
        onOpen: HelpSheet.show,
      );
      await tapOpen(tester);

      expect(tester.takeException(), isNull);
    });
  });

  group('in Settings', () {
    late AppDatabase db;

    setUp(() {
      SharedPreferences.setMockInitialValues({
        'settings.onboardingComplete': true,
      });
      db = createTestDatabase();
      mockVersion('1.0.0');
    });

    Widget settings({List<Override> overrides = const []}) {
      return app(
        const SettingsScreen(),
        overrides: [appDatabaseProvider.overrideWithValue(db), ...overrides],
      );
    }

    Future<void> pumpSettings(WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 3600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(settings());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> cleanup(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await db.close();
    }

    testWidgets('Help opens from the About card', (tester) async {
      await pumpSettings(tester);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings-help')),
        300,
      );
      await tester.pump();
      expect(find.byType(M3EListItem), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('settings-help')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.byType(HelpSheet), findsOneWidget);
      expect(find.text('Check-in'), findsOneWidget);
      expect(find.text('Streak freezes'), findsOneWidget);
      await cleanup(tester);
    });

    testWidgets('a new version is announced on open, once', (tester) async {
      tester.view.physicalSize = const Size(420, 3600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        settings(overrides: [whatsNewAutoShowProvider.overrideWithValue(true)]),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 600));

      expect(
        find.text('A warmer look and voice across the whole app.'),
        findsOneWidget,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(kWhatsNewSeenVersionKey), '1.0.0');
      await cleanup(tester);
    });
  });
}
