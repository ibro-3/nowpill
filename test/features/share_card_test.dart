import 'dart:async' show unawaited;
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/theme/app_surfaces.dart';
import 'package:nowpill/core/theme/app_theme.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/export/share_card_service.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/heatmap.dart';
import 'package:nowpill/features/habits/habit_detail_screen.dart';
import 'package:nowpill/features/habits/habit_icons.dart';
import 'package:nowpill/features/habits/habits_screen.dart';
import 'package:share_plus/share_plus.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// Shareable year card: the off-screen widget renders the 53×7 grid and the
/// streak chips, the service writes a real PNG, and sharing goes through the
/// share_plus platform channel. Template pre-fill must never create a habit
/// until the user confirms in the editor.
void main() {
  late AppDatabase db;
  late Directory tempDir;
  final shareCalls = <MethodCall>[];

  setUp(() {
    db = createTestDatabase();
    tempDir = Directory.systemTemp.createTempSync('share_card_test_');
    shareCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/share'),
          (call) async {
            shareCalls.add(call);
            return 'success';
          },
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tempDir.path,
        );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/share'),
          null,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await db.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  List<HeatmapDayState> sampleDays() => List.generate(53 * 7, (i) {
    return switch (i % 9) {
      0 => HeatmapDayState.missed,
      1 => HeatmapDayState.frozen,
      2 => HeatmapDayState.partial,
      3 => HeatmapDayState.skipped,
      _ => HeatmapDayState.done,
    };
  });

  Widget wrap(Widget child) {
    return ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: M3ETheme(data: M3EThemeData.light(), child: child),
      ),
    );
  }

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget child, {
    double height = 900,
  }) async {
    tester.view.physicalSize = Size(420, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(child));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('year card renders grid + streak text off-screen', (
    tester,
  ) async {
    final scheme = AppTheme.light().colorScheme;
    await pumpScreen(
      tester,
      YearShareCard(
        habitName: 'Read',
        accentColor: const Color(0xFF5B8DEF),
        days: sampleDays(),
        yearLabel: '2026',
        currentStreak: 12,
        bestStreak: 30,
        scheme: scheme,
        brightness: Brightness.light,
      ),
    );

    expect(find.text('Read'), findsOneWidget);
    expect(find.text('2026'), findsOneWidget);
    expect(find.textContaining('Current streak'), findsOneWidget);
    expect(find.textContaining('12'), findsWidgets);
    expect(find.textContaining('Best streak'), findsOneWidget);
    final tiles = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('share-card-tile-'),
    );
    expect(tester.widgetList(tiles), hasLength(53 * 7));
    expect(find.byKey(const ValueKey('share-card-decoration')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  testWidgets('renderYearCard exports a non-empty PNG and shares it', (
    tester,
  ) async {
    final repo = HabitRepository(db);
    final id = await repo.create(
      name: 'Read',
      color: kHabitColors[3],
      createdAt: DateTime(2026, 1, 1),
    );
    final habit = (await repo.getById(id))!;

    BuildContext? captured;
    final scheme = AppTheme.light().colorScheme;
    await pumpScreen(
      tester,
      Builder(
        builder: (context) {
          captured = context;
          return const SizedBox.shrink();
        },
      ),
    );

    final service = ShareCardService(
      context: captured!,
      temporaryDirectory: () async => tempDir,
    );
    // The service awaits real engine frames (endOfFrame, toImage) and real
    // file IO, while testWidgets runs in a fake-async zone where frames only
    // advance on pump(). Interleave pumps (fake zone) with short real-time
    // waits (runAsync) until the render future settles.
    var renderDone = false;
    final pending = service.renderYearCard(
      habit: habit,
      days: sampleDays(),
      yearLabel: '2026',
      brightness: Brightness.light,
      scheme: scheme,
      currentStreak: 12,
      bestStreak: 30,
    );
    unawaited(pending.then((_) => renderDone = true));
    for (var i = 0; i < 10 && !renderDone; i++) {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
    expect(renderDone, isTrue, reason: 'renderYearCard did not settle');
    final file = await pending;

    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(0));
    final bytes = file.readAsBytesSync();
    expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47], reason: 'PNG magic');

    var shareDone = false;
    ShareResult? shareResult;
    unawaited(
      service.shareYearCard(file, subject: 'Read').then((r) {
        shareDone = true;
        shareResult = r;
      }),
    );
    for (var i = 0; i < 10 && !shareDone; i++) {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(shareDone, isTrue, reason: 'shareYearCard did not settle');
    final result = shareResult!;
    expect(result.status, ShareResultStatus.success);
    expect(shareCalls, hasLength(1));
    expect(shareCalls.single.method, 'share');
    final shareArgs = shareCalls.single.arguments as Map<dynamic, dynamic>;
    expect(shareArgs['paths'], contains(file.path));

    await cleanup(tester);
  });

  testWidgets('editor template pick pre-fills without creating until confirm', (
    tester,
  ) async {
    await pumpScreen(tester, const HabitsScreen(), height: 2400);

    await tester.tap(find.bySemanticsLabel('New habit'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 1200));

    await tester.tap(find.byKey(const ValueKey('editor-start-from-template')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.ensureVisible(find.byKey(const ValueKey('template-wash-up')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('template-wash-up')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final nameField = tester.widget<M3ETextField>(
      find.byType(M3ETextField).first,
    );
    expect(nameField.controller!.text, 'Wash up after meals');
    expect(
      await db.select(db.habits).get(),
      isEmpty,
      reason: 'picking a template must not auto-create a habit',
    );

    await tester.tap(find.text('Add habit'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final habits = await db.select(db.habits).get();
    expect(habits, hasLength(1));
    expect(habits.single.name, 'Wash up after meals');
    expect(habits.single.iconKey, 'eat');
    expect(habits.single.color, kHabitColors[2]);

    await cleanup(tester);
  });

  testWidgets('detail overflow offers Share year card', (tester) async {
    final repo = HabitRepository(db);
    final id = await repo.create(
      name: 'Read',
      color: kHabitColors[3],
      createdAt: DateTime.now().subtract(const Duration(days: 400)),
    );

    await pumpScreen(tester, HabitDetailScreen(habitId: id), height: 1600);
    expect(find.byKey(const ValueKey('habit-share-menu')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('habit-share-menu')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Share year card'), findsOneWidget);

    await cleanup(tester);
  });

  test('card accent fills stay contrast-safe through AppSurfaces.fill', () {
    final scheme = AppTheme.light().colorScheme;
    for (final hex in kHabitColors) {
      final fill = AppSurfaces.fill(scheme, Color(hex));
      expect(
        AppSurfaces.contrast(fill, scheme.surfaceContainerHighest),
        greaterThanOrEqualTo(3),
        reason: 'palette color $hex',
      );
    }
  });
}
