// Captures 1.0 phone screenshots from the real widgets, headless.
//
// Run with:
//   flutter test tool/screenshots/capture_test.dart
// PNGs land in doc/screenshots/1.0/ (light and dark for Today, Habits list,
// Habits grid, habit detail + year heatmap, Stats, the Stats mood card, Chat,
// Search, Settings, the timer sheet, the evening wrap-up and the milestone
// ceremony). tool/compose_screenshots.py turns the light/dark pairs into the
// README splits and the Play screenshots.
//
// This lives outside test/ on purpose: it renders whole screens with the real
// fonts and writes files, which is slower than the unit suite and has no
// assertions worth gating CI on.
@Tags(['screenshots'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/chat_repository.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/data/timers/timer_session_store.dart';
import 'package:nowpill/data/updates/update_coordinator.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/habit_timer_state.dart';
import 'package:nowpill/features/habits/habit_providers.dart';
import 'package:nowpill/features/habits/widgets/habit_grid_row.dart';
import 'package:nowpill/features/habits/widgets/milestone_ceremony.dart';
import 'package:nowpill/features/settings/settings_screen.dart';
import 'package:nowpill/features/shell/feature_placeholders.dart';
import 'package:nowpill/features/stats/stats_screen.dart';
import 'package:nowpill/features/stats/widgets/mood_card.dart';
import 'package:nowpill/features/today/today_providers.dart';
import 'package:nowpill/main.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _output = 'doc/screenshots/1.0';
const _logicalSize = Size(390, 844);
const _pixelRatio = 2.0;
const _boundaryKey = Key('screenshot-boundary');

/// Loads the app font and the Material icons font so captures show real text
/// and glyphs instead of the test font's boxes.
///
/// Flutter's test font is Ahem; Nunito comes from the repo and MaterialIcons
/// from the Flutter SDK's cached material fonts.
Future<void> _loadFonts() async {
  final nunito = FontLoader('Nunito')
    ..addFont(_bytes(File('assets/fonts/Nunito-Variable.ttf')));
  await nunito.load();

  final icons = File(
    '${_flutterRoot()}/bin/cache/artifacts/material_fonts/'
    'MaterialIcons-Regular.otf',
  );
  if (icons.existsSync()) {
    final materialIcons = FontLoader('MaterialIcons')..addFont(_bytes(icons));
    await materialIcons.load();
  } else {
    // Captures still render; icons would show as boxes. Fail loudly instead of
    // silently shipping tofu.
    fail('MaterialIcons font not found at ${icons.path}');
  }
}

String _flutterRoot() {
  final env = Platform.environment['FLUTTER_ROOT'];
  if (env != null && env.isNotEmpty) return env;
  // .../flutter/bin/cache/dart-sdk/bin/dart -> .../flutter
  var dir = File(Platform.resolvedExecutable).parent.path;
  for (var i = 0; i < 4; i++) {
    dir = Directory(dir).parent.path;
  }
  return dir;
}

Future<ByteData> _bytes(File file) async =>
    ByteData.sublistView(await file.readAsBytes());

/// The release these 1.0 captures ship with.
///
/// pubspec.yaml is still on the previous version while this runs (the cycle's
/// bump is a later task), so reading it would bake a stale version into the
/// store assets. Update this with the next 1.0 capture refresh.
const _releaseVersion = '0.70.0';
const _releaseBuild = '32';

/// App metadata for the Settings capture: without the platform plugin the app
/// would show "Version 0.0.0".
PackageInfo _packageInfo() => PackageInfo(
  appName: 'NowPill',
  packageName: 'app.nowpill',
  version: _releaseVersion,
  buildNumber: _releaseBuild,
);

/// Pumps a few bounded frames. The app keeps ambient animations running, so
/// `pumpAndSettle` can time out; this lets springs finish without waiting for
/// every ticker to stop.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
}

/// Seeds a realistic 1.0 home screen: routines, streaks, a measurable habit,
/// a quit habit, history for the charts, and a few notes.
Future<AppDatabase> _seed() async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = AppDatabase.withExecutor(NativeDatabase.memory());
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  final habits = HabitRepository(db);
  final routine = await habits.createRoutine('Morning', 0xFF2DD4A8);

  final water = await habits.create(
    name: 'Drink water',
    color: 0xFF2DD4A8,
    iconKey: 'water',
    createdAt: today.subtract(const Duration(days: 120)),
  );
  final read = await habits.create(
    name: 'Read 20 pages',
    color: 0xFFFF6B5E,
    iconKey: 'read',
    targetAmount: 20,
    createdAt: today.subtract(const Duration(days: 90)),
    sortOrder: 1,
  );
  final stretch = await habits.create(
    name: 'Morning stretch',
    color: 0xFFFFB454,
    iconKey: 'fitness',
    scheduleType: HabitScheduleType.weekdays,
    weekdays: const [1, 3, 5],
    createdAt: today.subtract(const Duration(days: 60)),
    sortOrder: 2,
  );
  final meditate = await habits.create(
    name: 'Meditate',
    color: 0xFF5B8DEF,
    iconKey: 'meditate',
    createdAt: today.subtract(const Duration(days: 45)),
    sortOrder: 3,
  );
  await habits.create(
    name: 'Quit smoking',
    color: 0xFFEF5DA8,
    iconKey: 'heart',
    kind: HabitKind.quit,
    createdAt: today.subtract(const Duration(days: 40)),
    sortOrder: 4,
  );
  final journal = await habits.create(
    name: 'Journal',
    color: 0xFF9C6BFF,
    iconKey: 'mind',
    createdAt: today.subtract(const Duration(days: 200)),
    sortOrder: 5,
  );

  await habits.setHabitRoutine(water, routine);
  await habits.setHabitRoutine(stretch, routine);
  await habits.archive(journal);

  // 30 days of history with a couple of realistic gaps. Mood rides on the
  // water check-ins so the Stats mood card has a real split and trend.
  const moods = [4, 3, 5, 2, 4, 1, 5, 3];
  for (var i = 29; i >= 1; i--) {
    final date = formatDate(today.subtract(Duration(days: i)));
    if (i % 7 != 3) {
      await habits.checkIn(water, date);
      await habits.setCheckinMood(water, date, moods[i % moods.length]);
    }
    if (i % 4 != 0) {
      await habits.checkIn(read, date, amount: i.isEven ? 20 : 12);
    }
    if (i.isEven) await habits.checkIn(stretch, date);
    if (i % 3 != 1) await habits.checkIn(meditate, date);
  }

  // Today: some done, some still open so the dashboard has both states.
  await habits.checkIn(water, formatDate(today));
  await habits.checkIn(read, formatDate(today), amount: 12);

  final chat = ChatRepository(db);
  await chat.create('Morning walk done — the park was quiet today.');
  await chat.create('Idea: try the new sourdough recipe this weekend.');
  await chat.create('Bookmark: https://material.io/design');

  return db;
}

/// A minimal home for the ceremony capture: one habit on a six-day streak so
/// a single check-in crosses the 7-day milestone.
Future<AppDatabase> _seedMilestone() async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = AppDatabase.withExecutor(NativeDatabase.memory());
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final habits = HabitRepository(db);
  final meditate = await habits.create(
    name: 'Meditate',
    color: 0xFF2DD4A8,
    iconKey: 'meditate',
    createdAt: today.subtract(const Duration(days: 6)),
  );
  for (var i = 1; i <= 6; i++) {
    await habits.checkIn(
      meditate,
      formatDate(today.subtract(Duration(days: i))),
    );
  }
  return db;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(_loadFonts);

  // Both are @visibleForTesting members of shared_preferences; this tool is a
  // test, just outside the `test/` directory the analyzer recognises.
  // ignore: invalid_use_of_visible_for_testing_member
  setUp(SharedPreferences.resetStatic);

  Future<void> pumpApp(
    WidgetTester tester, {
    required String theme,
    required AppDatabase db,
    List<Override> overrides = const [],
    Map<String, Object> extraPrefs = const {},
  }) async {
    tester.view.physicalSize = _logicalSize * _pixelRatio;
    tester.view.devicePixelRatio = _pixelRatio;
    addTearDown(tester.view.reset);

    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({
      'settings.onboardingComplete': true,
      'settings.motionMode': 'standard',
      'settings.dynamicColor': false,
      'settings.themeMode': theme,
      'settings.localeCode': 'en',
      ...extraPrefs,
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          packageInfoProvider.overrideWith((ref) async => _packageInfo()),
          ...overrides,
        ],
        child: const RepaintBoundary(key: _boundaryKey, child: NowPillApp()),
      ),
    );
    await _settle(tester);
  }

  Future<void> capture(WidgetTester tester, String name) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_boundaryKey),
    );
    // PNG encoding runs on the engine's IO thread; the fake-async test zone
    // never pumps it, so it must run in real async (`runAsync`) or the test
    // hangs. `toImageSync` keeps the capture itself synchronous.
    final image = boundary.toImageSync(pixelRatio: _pixelRatio);
    final data = await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.png),
    );
    // Synchronous file I/O: real async work cannot complete inside the test's
    // fake-async zone.
    final file = File('$_output/$name.png')..createSync(recursive: true);
    file.writeAsBytesSync(data!.buffer.asUint8List());
    image.dispose();
  }

  Future<void> disposeApp(WidgetTester tester, AppDatabase db) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await db.close();
  }

  Future<void> captureTabSet(WidgetTester tester, String theme) async {
    final db = await _seed();
    await pumpApp(tester, theme: theme, db: db);

    expect(find.text('Drink water'), findsWidgets);
    await capture(tester, 'today-$theme');

    await tester.tap(find.text('Habits').last);
    await _settle(tester);
    expect(find.text('Read 20 pages'), findsWidgets);
    await capture(tester, 'habits-list-$theme');

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NowPillApp)),
    );
    container.read(habitsViewModeProvider.notifier).set(HabitsViewMode.grid);
    await _settle(tester);
    expect(find.byType(HabitGridRow), findsWidgets);
    await capture(tester, 'habits-grid-$theme');

    // Habit detail and its year heatmap, opened from the grid row.
    await tester.tap(find.text('Read 20 pages').first);
    await _settle(tester);
    expect(find.text('Month'), findsWidgets);
    await capture(tester, 'habit-detail-$theme');
    await tester.tap(find.text('Year').first);
    await _settle(tester);
    await capture(tester, 'habit-year-$theme');
    await tester.tap(find.bySemanticsLabel('Back').first);
    await _settle(tester);

    await tester.tap(find.text('Stats').last);
    await _settle(tester);
    // The leaderboard card can sit below the phone viewport in a lazy list;
    // the screen itself is the reliable marker.
    expect(find.byType(StatsScreen), findsOneWidget);
    await capture(tester, 'stats-$theme');

    // The mood card is below the fold; scroll it into view so the capture
    // proves the new card renders with data instead of only the hero.
    final statsScroll = find
        .descendant(
          of: find.byType(StatsScreen),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.byType(MoodCard),
      400,
      scrollable: statsScroll,
    );
    await _settle(tester);
    await capture(tester, 'stats-mood-$theme');

    await tester.tap(find.text('To me').last);
    await _settle(tester);
    await capture(tester, 'chat-$theme');

    await tester.tap(find.byType(SearchAction).first);
    await _settle(tester);
    await tester.enterText(find.byType(EditableText), 'read');
    await _settle(tester);
    await capture(tester, 'search-$theme');
    await tester.tap(find.bySemanticsLabel('Back').first);
    await _settle(tester);

    await tester.tap(find.byType(SettingsAction).first);
    await _settle(tester);
    await capture(tester, 'settings-$theme');

    // The data section (backup health, restore) sits far down the settings list.
    final settingsScroll = find
        .descendant(
          of: find.byType(SettingsScreen),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('backup-health')),
      400,
      scrollable: settingsScroll,
    );
    // The row lands right under the app bar; nudge back so the data card and
    // the sync section are both framed.
    await tester.drag(settingsScroll, const Offset(0, 160));
    await _settle(tester);
    await capture(tester, 'settings-data-$theme');

    await disposeApp(tester, db);
  }

  Future<void> captureTimer(WidgetTester tester, String theme) async {
    final db = await _seed();
    final habits = HabitRepository(db);
    final focus = await habits.create(
      name: 'Deep work',
      color: 0xFF5B8DEF,
      iconKey: 'work',
      targetAmount: 25,
      timed: true,
      sortOrder: 6,
    );
    final now = DateTime.now();
    // A session started a few minutes ago so the sheet shows a real ring
    // instead of a zeroed clock.
    final session = HabitTimerState(
      habitId: focus,
      dayKey: formatDate(now),
      target: const Duration(minutes: 25),
      startedAt: now.subtract(const Duration(minutes: 7, seconds: 20)),
      running: true,
    );
    await pumpApp(
      tester,
      theme: theme,
      db: db,
      extraPrefs: {
        '${TimerSessionStore.prefix}$focus': jsonEncode(session.toJson()),
      },
    );
    final timerButton = find.byKey(ValueKey('habit-timer-$focus'));
    await tester.ensureVisible(timerButton);
    await tester.tap(timerButton);
    await _settle(tester);
    expect(find.text('Deep work'), findsWidgets);
    await capture(tester, 'timer-$theme');
    await disposeApp(tester, db);
  }

  Future<void> captureWrapUp(WidgetTester tester, String theme) async {
    final db = await _seed();
    final now = DateTime.now();
    final evening = DateTime(now.year, now.month, now.day, 21);
    await pumpApp(
      tester,
      theme: theme,
      db: db,
      overrides: [
        wrapUpAutoShowProvider.overrideWithValue(true),
        wrapUpClockProvider.overrideWithValue(() => evening),
      ],
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Wrapping up the day'), findsOneWidget);
    await capture(tester, 'wrap-up-$theme');
    await disposeApp(tester, db);
  }

  Future<void> captureCeremony(WidgetTester tester, String theme) async {
    final db = await _seedMilestone();
    await pumpApp(tester, theme: theme, db: db);
    await tester.tap(find.bySemanticsLabel('Check in Meditate').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.byType(MilestoneCeremony), findsOneWidget);
    await capture(tester, 'milestone-ceremony-$theme');
    await disposeApp(tester, db);
  }

  for (final theme in ['light', 'dark']) {
    testWidgets('main tabs ($theme)', (tester) async {
      await captureTabSet(tester, theme);
    });

    testWidgets('timer sheet ($theme)', (tester) async {
      await captureTimer(tester, theme);
    });

    testWidgets('evening wrap-up ($theme)', (tester) async {
      await captureWrapUp(tester, theme);
    });

    testWidgets('milestone ceremony ($theme)', (tester) async {
      await captureCeremony(tester, theme);
    });
  }
}
