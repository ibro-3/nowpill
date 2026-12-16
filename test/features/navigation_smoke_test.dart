import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:nowpill/core/router/app_router.dart';
import 'package:nowpill/data/repositories/chat_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/features/chat/chat_providers.dart';
import 'package:nowpill/features/chat/voice/voice_playback.dart';
import 'package:nowpill/features/habits/archived_habits_screen.dart';
import 'package:nowpill/features/planner/planner_sheet.dart';
import 'package:nowpill/features/today/selected_day.dart';
import 'package:nowpill/main.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/test_database.dart';
import '../helpers/silent_audio_engine.dart';

/// Counts stops so a tab switch can be asserted without real audio.
class _SpyPlaybackController extends VoicePlaybackController {
  _SpyPlaybackController() : super(engine: SilentAudioEngine());

  int stops = 0;

  @override
  Duration? knownDuration(String path) => const Duration(seconds: 12);

  @override
  Future<Duration?> probeDuration(String path) async =>
      const Duration(seconds: 12);

  @override
  Future<void> stop() async {
    stops++;
  }
}

/// IA cohesion: every feature has one canonical home.
///
/// - Today: the daily loop and search.
/// - Habits: the habit library, the planner entry, templates and the
///   archived-habit manager.
/// - Stats: growth, trophies and sharing.
/// - To me: the journal.
/// - Settings: a pushed route.
///
/// The expanded rail only carries destinations that are not already in an
/// app bar, so Archived habits must not appear there.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'settings.onboardingComplete': true,
    });
  });

  /// Boots the real app with an isolated in-memory DB and registers teardown
  /// that flushes drift's stream timers and closes it inside the test zone.
  Future<void> boot(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final db = createTestDatabase();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await db.close();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const NowPillApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('expanded rail lists Search but not Archived habits', (
    tester,
  ) async {
    await boot(tester, const Size(1280, 900));

    final rail = find.byType(M3ENavigationRail);
    expect(rail, findsOneWidget);
    expect(
      find.descendant(of: rail, matching: find.text('Search')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: rail, matching: find.text('Archived habits')),
      findsNothing,
      reason: 'Archived habits has one home: the Habits app bar',
    );

    // Archived habits stays reachable from its canonical home.
    await tester.tap(find.descendant(of: rail, matching: find.text('Habits')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // The action lives in the app-bar overflow now.
    await tester.tap(find.byIcon(M3EIcons.more_vert));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Archived habits'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(ArchivedHabitsScreen), findsOneWidget);
  });

  testWidgets('Habits keeps the planner entry', (tester) async {
    await boot(tester, const Size(390, 844));

    await tester.tap(find.text('Habits').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // The planner lives in the app-bar overflow now.
    await tester.tap(find.byIcon(M3EIcons.more_vert));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Planner'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(PlannerSheet), findsOneWidget);
  });

  testWidgets('picking a planner day opens it on Today', (tester) async {
    await boot(tester, const Size(390, 844));

    await tester.tap(find.text('Habits').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byIcon(M3EIcons.more_vert));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Planner'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(PlannerSheet), findsOneWidget);
    // Let the sheet's entrance spring settle: day cells are only hittable
    // once the sheet has slid fully into place.
    await tester.pump(const Duration(milliseconds: 500));

    // A day that is not today: today follows the clock instead of pinning.
    final now = DateTime.now();
    final target = DateTime(now.year, now.month, now.day == 1 ? 2 : 1);
    await tester.tap(
      find
          .descendant(
            of: find.byType(PlannerSheet),
            matching: find.text('${target.day}'),
          )
          .first,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NowPillApp)),
    );
    expect(container.read(selectedDayProvider), target);
    expect(
      tester
          .widget<M3ENavigationBar>(find.byType(M3ENavigationBar))
          .selectedIndex,
      0,
      reason: 'the picked day is shown on the Today branch',
    );
  });

  testWidgets('leaving the To me branch stops voice playback', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final voiceDir = Directory.systemTemp.createTempSync('nowpill-voice-nav');
    addTearDown(() {
      if (voiceDir.existsSync()) voiceDir.deleteSync(recursive: true);
    });
    final path = p.join(voiceDir.path, 'memo.m4a');
    File(path).writeAsBytesSync([0, 1, 2]);

    final db = createTestDatabase();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await db.close();
    });
    await ChatRepository(db)
        .create('memo text', audioPath: path, transcript: 'memo text');

    final spy = _SpyPlaybackController();
    addTearDown(spy.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          voiceMemoDirectoryProvider.overrideWith((ref) async => voiceDir.path),
          voicePlaybackProvider.overrideWithValue(spy),
        ],
        child: const NowPillApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(
      find.descendant(
        of: find.byType(M3ENavigationBar),
        matching: find.text('To me'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(ValueKey('voice-play-$path')), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(M3ENavigationBar),
        matching: find.text('Today'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(spy.stops, 1, reason: 'leaving chat stops the shared player');
  });

  test('archived habits deep link still resolves to its own route', () {
    final router = buildRouter();
    addTearDown(router.dispose);

    final match = router.configuration.findMatch(
      Uri.parse(AppRoutes.archivedHabits),
    );
    var leaf = match.matches.last;
    while (leaf is ShellRouteMatch) {
      leaf = leaf.matches.last;
    }
    expect(
      (leaf as RouteMatch).route.name,
      AppRouteNames.archivedHabits,
      reason: 'the /habits/:id branch must not shadow /habits/archived',
    );
  });
}
