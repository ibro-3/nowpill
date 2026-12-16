import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:nowpill/core/widgets/app_icon_button.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/chat_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/features/chat/chat_providers.dart';
import 'package:nowpill/features/chat/chat_screen.dart';
import 'package:nowpill/features/chat/voice/voice_memo_service.dart';
import 'package:nowpill/features/chat/voice/voice_playback.dart';
import 'package:nowpill/features/chat/widgets/note_card.dart';
import 'package:nowpill/main.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/test_database.dart';
import '../helpers/silent_audio_engine.dart';

/// Records to real files in the temp voice folder so discard and playback
/// have something on disk to see, without touching a platform channel.
class _FakeVoiceMemoRecorder implements VoiceMemoRecorder {
  final started = <String>[];
  int stops = 0;
  int cancels = 0;
  bool permission = true;

  @override
  Future<bool> ensurePermission() async => permission;

  @override
  Future<void> start(String path) async {
    started.add(path);
    File(path).createSync(recursive: true);
  }

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> cancel() async => cancels++;
}

class _FakeVoiceMemoTranscriber implements VoiceMemoTranscriber {
  _FakeVoiceMemoTranscriber({this.available = true});

  bool available;
  String transcript = 'hello there';

  @override
  Future<bool> initialize() async => available;

  @override
  Future<void> start(void Function(String text, bool isFinal) onResult) async {
    if (transcript.isNotEmpty) onResult(transcript, true);
  }

  @override
  Future<void> stop() async {}
}

/// Keeps [initialize] pending until the test completes it, so Stop can land
/// in the middle of a transcriber start.
class _PendingVoiceMemoTranscriber implements VoiceMemoTranscriber {
  final initialized = Completer<bool>();
  final started = <void Function(String text, bool isFinal)>[];
  int stops = 0;

  @override
  Future<bool> initialize() => initialized.future;

  @override
  Future<void> start(void Function(String text, bool isFinal) onResult) async {
    started.add(onResult);
  }

  @override
  Future<void> stop() async => stops++;
}

/// Fails like a busy microphone so the error path can be asserted.
class _FailingVoiceMemoRecorder extends _FakeVoiceMemoRecorder {
  @override
  Future<void> start(String path) async {
    throw StateError('microphone busy');
  }
}

/// Holds [start] open until the test completes it, so a tab switch can land
/// while the microphone is still opening.
class _PendingStartVoiceMemoRecorder extends _FakeVoiceMemoRecorder {
  final startCompleter = Completer<void>();

  @override
  Future<void> start(String path) async {
    await startCompleter.future;
    await super.start(path);
  }
}

/// A playback controller that never touches a real audio engine.
class _FakePlaybackController extends VoicePlaybackController {
  _FakePlaybackController() : super(engine: SilentAudioEngine());

  static const duration = Duration(seconds: 12);

  @override
  Duration? knownDuration(String path) => duration;

  @override
  Future<Duration?> probeDuration(String path) async => duration;
}

/// Records what the UI asks the shared player to do without touching audio.
class _SpyPlaybackController extends _FakePlaybackController {
  final toggled = <String>[];
  int stops = 0;

  @override
  Future<void> toggle(String path) async {
    toggled.add(path);
  }

  @override
  Future<void> stop() async {
    stops++;
  }
}

/// End-to-end widget coverage for the personal chat destination.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'settings.onboardingComplete': true,
      'settings.motionMode': 'standard',
    });
  });

  Future<void> boot(
    WidgetTester tester,
    AppDatabase db, {
    List<Override> overrides = const [],
    VoicePlaybackController? playback,
  }) async {
    final controller = playback ?? _FakePlaybackController();
    if (playback == null) addTearDown(controller.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          voicePlaybackProvider.overrideWithValue(controller),
          ...overrides,
        ],
        child: const NowPillApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('To me').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// A real temp folder so voice files exist on disk like on a device.
  ///
  /// Synchronous on purpose: widget tests run in a fake-async zone where
  /// awaited real file I/O never completes.
  Directory createVoiceDirectory() {
    final dir = Directory.systemTemp.createTempSync('nowpill-voice-test');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    return dir;
  }

  /// Provider overrides that make the voice flow runnable in a widget test.
  List<Override> voiceOverrides({
    required Directory voiceDir,
    required VoiceMemoRecorder recorder,
    required VoiceMemoTranscriber transcriber,
    bool available = true,
  }) => [
    voiceMemoAvailableProvider.overrideWithValue(available),
    voiceMemoRecorderProvider.overrideWithValue(recorder),
    voiceMemoTranscriberProvider.overrideWithValue(transcriber),
    voiceMemoDirectoryProvider.overrideWith((ref) async => voiceDir.path),
  ];

  Future<void> cleanup(WidgetTester tester, AppDatabase db) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();
  }

  /// Matches the quote block rendered above a reply's body.
  Finder quoteBlocks() => find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith('chat-quote-'),
  );

  testWidgets('a long note stream builds only the visible bubbles', (
    tester,
  ) async {
    final db = createTestDatabase();
    final repo = ChatRepository(db);
    for (var i = 0; i < 200; i++) {
      await repo.create('note $i');
    }
    await boot(tester, db);
    // The list is lazy and the history is paged: a 200-note stream must not
    // build 200 bubbles, and the oldest page is not even mounted yet.
    expect(find.byType(NoteCard).evaluate().length, lessThan(60));
    expect(find.text('note 0'), findsNothing);
    await cleanup(tester, db);
  });

  testWidgets('empty stream offers a single primary action', (tester) async {
    final db = createTestDatabase();
    await boot(tester, db);

    expect(find.text('A quiet corner for your thoughts'), findsOneWidget);
    expect(
      find.widgetWithText(M3EButton, 'Write your first note'),
      findsOneWidget,
    );
    expect(find.byType(M3ETextField), findsOneWidget);

    await cleanup(tester, db);
  });

  testWidgets('sending a note appends it and clearing disables Send', (
    tester,
  ) async {
    final db = createTestDatabase();
    await boot(tester, db);

    // The merged semantics node sits above the M3EIconButton (AppIconButton
    // merges the tooltip label onto the tappable node), so search downward.
    final sendButton = find
        .descendant(
          of: find.bySemanticsLabel('Send note').last,
          matching: find.byType(M3EIconButton),
        )
        .last;
    expect(
      tester.widget<M3EIconButton>(sendButton).onPressed,
      isNull,
      reason: 'Send is disabled while the composer is empty',
    );
    await tester.enterText(find.byType(M3ETextField), '  remember the milk  ');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('remember the milk'), findsOneWidget);
    // The day heading shares its label with the Today nav destination.
    expect(find.text('Today'), findsNWidgets(2));
    expect(find.byType(M3ETextField), findsOneWidget);

    await cleanup(tester, db);
  });

  testWidgets('a note can be deleted after confirmation', (tester) async {
    final db = createTestDatabase();
    await boot(tester, db);

    await tester.enterText(find.byType(M3ETextField), 'delete me');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('delete me'), findsOneWidget);

    await tester.longPress(find.text('delete me'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('chat-action-delete')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Delete note?'), findsOneWidget);

    await tester.tap(find.widgetWithText(M3EButton, 'Delete').last);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('delete me'), findsNothing);

    await cleanup(tester, db);
  });

  testWidgets('bubble keys are pruned when a note is deleted', (tester) async {
    final db = createTestDatabase();
    await ChatRepository(db).create('first note');
    await ChatRepository(db).create('second note');
    await boot(tester, db);

    int bubbleKeys() =>
        (tester.state(find.byType(ChatScreen)) as dynamic).debugBubbleKeyCount
            as int;
    expect(bubbleKeys(), 2);

    await tester.longPress(find.text('first note'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('chat-action-delete')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.widgetWithText(M3EButton, 'Delete').last);
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      bubbleKeys(),
      1,
      reason: 'a key for a note that left the stream only leaks memory',
    );

    await cleanup(tester, db);
  });

  testWidgets('a reply whose parent was deleted renders without a quote', (
    tester,
  ) async {
    final db = createTestDatabase();
    final repo = ChatRepository(db);
    await repo.create('parent note');
    final parent = (await repo.getAll()).single;
    await repo.create('orphan reply', parentUuid: parent.uuid);
    await repo.delete(parent.id);

    await boot(tester, db);

    expect(find.text('orphan reply'), findsOneWidget);
    expect(quoteBlocks(), findsNothing);
    expect(find.text('parent note'), findsNothing);
    expect(tester.takeException(), isNull);

    await cleanup(tester, db);
  });

  testWidgets('long-press a note, reply, and see the quote', (tester) async {
    final db = createTestDatabase();
    await boot(tester, db);

    await tester.enterText(find.byType(M3ETextField), 'first');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump(const Duration(milliseconds: 400));

    await tester.longPress(find.text('first'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byKey(const ValueKey('chat-action-reply')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chat-action-reply')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Replying to'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-cancel-reply')), findsOneWidget);

    await tester.enterText(find.byType(M3ETextField), 'answer');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('answer'), findsOneWidget);
    expect(find.text('Replying to'), findsNothing);
    final quote = quoteBlocks();
    expect(quote, findsOneWidget);
    expect(
      find.descendant(of: quote, matching: find.text('first')),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(quote).dy,
      lessThan(tester.getTopLeft(find.text('answer')).dy),
      reason: 'the quote sits above the reply body',
    );

    await cleanup(tester, db);
  });

  testWidgets('tapping a quote whose parent is off-screen opens the original', (
    tester,
  ) async {
    final db = createTestDatabase();
    final repo = ChatRepository(db);
    await repo.create('the original note');
    final parent = (await repo.getAll()).single;
    // Enough notes that the parent scrolls out of the list and its bubble
    // is no longer built (the ListView only keeps what is near the viewport).
    for (var i = 0; i < 30; i++) {
      await repo.create('filler note $i');
    }
    await repo.create('a reply far below', parentUuid: parent.uuid);

    await boot(tester, db);

    // The lazy list estimates its extent from built children, so a single
    // jump can stop short of the real bottom; scroll until the reply is
    // actually laid out.
    final chatList = find.byType(ListView).last;
    await tester.scrollUntilVisible(
      find.text('a reply far below'),
      300,
      scrollable: find.descendant(
        of: chatList,
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pump();

    final reply = (await repo.getAll()).firstWhere(
      (note) => note.body == 'a reply far below',
    );
    expect(find.byKey(const ValueKey('chat-quote-fallback')), findsNothing);

    await tester.tap(find.byKey(ValueKey('chat-quote-${reply.uuid}')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final fallback = find.byKey(const ValueKey('chat-quote-fallback'));
    expect(
      fallback,
      findsOneWidget,
      reason: 'an unbuilt parent still opens from the quote',
    );
    expect(tester.widget<Text>(fallback).data, 'the original note');

    await cleanup(tester, db);
  });

  testWidgets('swiping a bubble left starts a reply', (tester) async {
    final db = createTestDatabase();
    await boot(tester, db);

    await tester.enterText(find.byType(M3ETextField), 'first');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump(const Duration(milliseconds: 400));

    await tester.drag(find.text('first'), const Offset(-300, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('Replying to'), findsOneWidget);
    // One body in the bubble (it stays in the stream) and one in the strip.
    expect(find.text('first'), findsNWidgets(2));

    await cleanup(tester, db);
  });

  testWidgets('long-press menu copies the note body', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments;
          if (args is Map) copied = args['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    final db = createTestDatabase();
    await boot(tester, db);

    await tester.enterText(find.byType(M3ETextField), 'remember the milk');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump(const Duration(milliseconds: 400));

    await tester.longPress(find.text('remember the milk'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('chat-action-copy')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(copied, 'remember the milk');

    await cleanup(tester, db);
  });

  testWidgets('the action sheet has a generic title, not the note body', (
    tester,
  ) async {
    // The sheet title is only painted by the adaptive side sheet, so open
    // the app wide enough for that presentation.
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final db = createTestDatabase();
    await boot(tester, db);

    await tester.enterText(find.byType(M3ETextField), 'private thought');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump(const Duration(milliseconds: 400));

    await tester.longPress(find.text('private thought'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Note actions'), findsOneWidget);
    expect(
      find.text('private thought'),
      findsOneWidget,
      reason: 'the body stays in the bubble and is not repeated as the title',
    );

    await cleanup(tester, db);
  });

  testWidgets('chat renders without overflow at 2x text on a 320dp phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(() => tester.platformDispatcher.textScaleFactorTestValue = 1.0);

    final db = createTestDatabase();
    await ChatRepository(db).create(
      'A long note that has to wrap onto many lines at twice the text size '
              'inside a bubble that is at most most of the pane wide. ' *
          4,
    );
    await boot(tester, db);
    expect(tester.takeException(), isNull, reason: 'chat overflowed');
    await cleanup(tester, db);
  });

  testWidgets('a voice memo bubble renders without overflow at 2x text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(() => tester.platformDispatcher.textScaleFactorTestValue = 1.0);

    final db = createTestDatabase();
    final voiceDir = createVoiceDirectory();
    final path = p.join(voiceDir.path, 'memo.m4a');
    File(path).writeAsBytesSync([0, 1, 2]);
    final longText =
        'A transcript long enough to wrap over several lines at twice the '
            'text size inside a bubble that is most of the pane wide. ' *
        3;
    await ChatRepository(db)
        .create(longText, audioPath: path, transcript: longText);

    await boot(
      tester,
      db,
      overrides: [
        voiceMemoDirectoryProvider.overrideWith((ref) async => voiceDir.path),
      ],
    );
    expect(tester.takeException(), isNull, reason: 'voice bubble overflowed');

    await cleanup(tester, db);
  });

  testWidgets('record, stop, send a voice memo with transcript', (
    tester,
  ) async {
    final db = createTestDatabase();
    final voiceDir = createVoiceDirectory();
    final recorder = _FakeVoiceMemoRecorder();
    await boot(
      tester,
      db,
      overrides: voiceOverrides(
        voiceDir: voiceDir,
        recorder: recorder,
        transcriber: _FakeVoiceMemoTranscriber(),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('chat-mic')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      find.byKey(const ValueKey('chat-record-stop')),
      findsOneWidget,
      reason: 'recording starts and offers Stop',
    );

    await tester.tap(find.byKey(const ValueKey('chat-record-stop')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const ValueKey('chat-draft')), findsOneWidget);
    expect(find.text('hello there'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('chat-draft-send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final notes = await ChatRepository(db).getAll();
    expect(notes, hasLength(1));
    expect(notes.single.transcript, 'hello there');
    expect(notes.single.audioPath, isNotNull);
    expect(p.dirname(notes.single.audioPath!), voiceDir.path);
    expect(notes.single.audioPath, endsWith('.m4a'));
    expect(File(notes.single.audioPath!).existsSync(), isTrue);

    await cleanup(tester, db);
  });

  testWidgets('a transcript over the note limit still sends', (tester) async {
    final db = createTestDatabase();
    final voiceDir = createVoiceDirectory();
    final transcriber = _FakeVoiceMemoTranscriber()
      ..transcript = 'word ' * 1000; // 5000 chars, over kMaxChatNoteLength.
    await boot(
      tester,
      db,
      overrides: voiceOverrides(
        voiceDir: voiceDir,
        recorder: _FakeVoiceMemoRecorder(),
        transcriber: transcriber,
      ),
    );

    await tester.tap(find.byKey(const ValueKey('chat-mic')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byKey(const ValueKey('chat-record-stop')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byKey(const ValueKey('chat-draft-send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final notes = await ChatRepository(db).getAll();
    expect(notes, hasLength(1), reason: 'the memo must not be unsendable');
    expect(notes.single.body.length, kMaxChatNoteLength);
    expect(notes.single.transcript!.length, kMaxChatNoteLength);
    expect(notes.single.audioPath, isNotNull);

    await cleanup(tester, db);
  });

  testWidgets('a double tap on Send inserts the memo once', (tester) async {
    final db = createTestDatabase();
    final voiceDir = createVoiceDirectory();
    await boot(
      tester,
      db,
      overrides: voiceOverrides(
        voiceDir: voiceDir,
        recorder: _FakeVoiceMemoRecorder(),
        transcriber: _FakeVoiceMemoTranscriber(),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('chat-mic')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byKey(const ValueKey('chat-record-stop')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final send = find.byKey(const ValueKey('chat-draft-send'));
    await tester.tap(send);
    await tester.tap(send); // Before the first insert settles.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(await ChatRepository(db).getAll(), hasLength(1));

    await cleanup(tester, db);
  });

  testWidgets('the mic asks before replacing a draft', (tester) async {
    final db = createTestDatabase();
    final voiceDir = createVoiceDirectory();
    final recorder = _FakeVoiceMemoRecorder();
    await boot(
      tester,
      db,
      overrides: voiceOverrides(
        voiceDir: voiceDir,
        recorder: recorder,
        transcriber: _FakeVoiceMemoTranscriber(),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('chat-mic')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byKey(const ValueKey('chat-record-stop')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('chat-draft')), findsOneWidget);

    // Cancel keeps the pending draft and starts nothing.
    await tester.tap(find.byKey(const ValueKey('chat-mic')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Discard draft?'), findsOneWidget);
    await tester.tap(find.widgetWithText(M3EButton, 'Cancel').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(recorder.started, hasLength(1));
    expect(find.byKey(const ValueKey('chat-draft')), findsOneWidget);

    // Confirming replaces the draft with a fresh recording.
    await tester.tap(find.byKey(const ValueKey('chat-mic')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.widgetWithText(M3EButton, 'Discard').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(recorder.started, hasLength(2));
    expect(find.byKey(const ValueKey('chat-draft')), findsNothing);
    expect(find.byKey(const ValueKey('chat-record-stop')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('chat-record-cancel')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await cleanup(tester, db);
  });

  testWidgets('starting a recording stops playback first', (tester) async {
    final db = createTestDatabase();
    final voiceDir = createVoiceDirectory();
    final spy = _SpyPlaybackController();
    addTearDown(spy.dispose);
    await boot(
      tester,
      db,
      playback: spy,
      overrides: [
        ...voiceOverrides(
          voiceDir: voiceDir,
          recorder: _FakeVoiceMemoRecorder(),
          transcriber: _FakeVoiceMemoTranscriber(),
        ),
      ],
    );

    await tester.tap(find.byKey(const ValueKey('chat-mic')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(spy.stops, 1, reason: 'the mic must not record over audio');

    await tester.tap(find.byKey(const ValueKey('chat-record-cancel')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await cleanup(tester, db);
  });

  testWidgets('the voice sweep keeps a file touched after it started', (
    tester,
  ) async {
    final db = createTestDatabase();
    final voiceDir = createVoiceDirectory();
    // An old orphan proves the sweep ran; the recent file must survive it.
    final orphan = File(p.join(voiceDir.path, 'orphan.m4a'))
      ..writeAsBytesSync([0]);
    orphan.setLastModifiedSync(
      DateTime.now().subtract(const Duration(days: 1)),
    );
    final inFlight = File(p.join(voiceDir.path, 'in-flight.m4a'))
      ..writeAsBytesSync([0]);
    inFlight.setLastModifiedSync(
      DateTime.now().add(const Duration(minutes: 1)),
    );

    await boot(
      tester,
      db,
      overrides: [
        voiceMemoDirectoryProvider.overrideWith((ref) async => voiceDir.path),
      ],
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(orphan.existsSync(), isFalse, reason: 'the sweep ran');
    expect(inFlight.existsSync(), isTrue, reason: 'a fresh file may be in use');

    await cleanup(tester, db);
  });

  testWidgets('a double tap on the mic starts one recording', (tester) async {
    final db = createTestDatabase();
    final voiceDir = createVoiceDirectory();
    final recorder = _FakeVoiceMemoRecorder();
    await boot(
      tester,
      db,
      overrides: voiceOverrides(
        voiceDir: voiceDir,
        recorder: recorder,
        transcriber: _FakeVoiceMemoTranscriber(),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('chat-mic')));
    await tester.tap(find.byKey(const ValueKey('chat-mic')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(recorder.started, hasLength(1));

    await tester.tap(find.byKey(const ValueKey('chat-record-cancel')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await cleanup(tester, db);
  });

  testWidgets('leaving the To me branch cancels an active recording', (
    tester,
  ) async {
    final db = createTestDatabase();
    final voiceDir = createVoiceDirectory();
    final recorder = _FakeVoiceMemoRecorder();
    await boot(
      tester,
      db,
      overrides: voiceOverrides(
        voiceDir: voiceDir,
        recorder: recorder,
        transcriber: _FakeVoiceMemoTranscriber(),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('chat-mic')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('chat-record-stop')), findsOneWidget);

    // The chat branch stays alive in the IndexedStack, so switching tabs
    // must cancel the mic even though the screen is never disposed.
    await tester.tap(find.text('Today').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(recorder.cancels, 1, reason: 'the mic must not record offstage');

    await tester.tap(find.text('To me').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(const ValueKey('chat-record-stop')),
      findsNothing,
      reason: 'the recording state was reset, not just hidden',
    );

    await cleanup(tester, db);
  });

  testWidgets('leaving the branch while the mic opens still cancels', (
    tester,
  ) async {
    final db = createTestDatabase();
    final voiceDir = createVoiceDirectory();
    final recorder = _PendingStartVoiceMemoRecorder();
    await boot(
      tester,
      db,
      overrides: voiceOverrides(
        voiceDir: voiceDir,
        recorder: recorder,
        transcriber: _FakeVoiceMemoTranscriber(),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('chat-mic')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('chat-record-stop')), findsNothing);

    // The branch leaves while recorder.start is still opening the mic, so
    // the TickerMode listener cannot cancel: _recording is not set yet.
    await tester.tap(find.text('Today').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    recorder.startCompleter.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(recorder.cancels, 1, reason: 'the mic must not stay open offstage');
    expect(find.byKey(const ValueKey('chat-record-stop')), findsNothing);

    await tester.tap(find.text('To me').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('chat-record-stop')), findsNothing);

    await cleanup(tester, db);
  });

  testWidgets('stop during a pending transcriber start leaves it stopped', (
    tester,
  ) async {
    final db = createTestDatabase();
    final voiceDir = createVoiceDirectory();
    final transcriber = _PendingVoiceMemoTranscriber();
    await boot(
      tester,
      db,
      overrides: voiceOverrides(
        voiceDir: voiceDir,
        recorder: _FakeVoiceMemoRecorder(),
        transcriber: transcriber,
      ),
    );

    await tester.tap(find.byKey(const ValueKey('chat-mic')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('chat-record-stop')), findsOneWidget);

    // Stop runs up to its first await, then initialize settles while the
    // recording is still being torn down: start must not run any more. The
    // callback is invoked directly so the microtask order is deterministic.
    final stop = tester.widget<AppIconButton>(
      find.byKey(const ValueKey('chat-record-stop')),
    );
    stop.onPressed!();
    transcriber.initialized.complete(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      transcriber.started,
      isEmpty,
      reason: 'a stale initialize must not start listening after Stop',
    );
    expect(transcriber.stops, 1);

    await cleanup(tester, db);
  });

  testWidgets('a failed recorder start re-enables the mic and says why', (
    tester,
  ) async {
    final db = createTestDatabase();
    final voiceDir = createVoiceDirectory();
    await boot(
      tester,
      db,
      overrides: voiceOverrides(
        voiceDir: voiceDir,
        recorder: _FailingVoiceMemoRecorder(),
        transcriber: _FakeVoiceMemoTranscriber(),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('chat-mic')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Could not start recording'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-record-stop')), findsNothing);
    final mic = tester.widget<M3EIconButton>(
      find.descendant(
        of: find.byKey(const ValueKey('chat-mic')),
        matching: find.byType(M3EIconButton),
      ),
    );
    expect(mic.onPressed, isNotNull, reason: 'the mic is usable again');

    await cleanup(tester, db);
  });

  testWidgets('a long draft transcript stays bounded at 2x text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(() => tester.platformDispatcher.textScaleFactorTestValue = 1.0);

    final db = createTestDatabase();
    final voiceDir = createVoiceDirectory();
    final transcriber = _FakeVoiceMemoTranscriber()
      ..transcript =
          'A very long transcript that keeps going and going so the draft '
              'card has to bound it instead of growing off the screen. ' *
          12;
    await boot(
      tester,
      db,
      overrides: voiceOverrides(
        voiceDir: voiceDir,
        recorder: _FakeVoiceMemoRecorder(),
        transcriber: transcriber,
      ),
    );

    await tester.tap(find.byKey(const ValueKey('chat-mic')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byKey(const ValueKey('chat-record-stop')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const ValueKey('chat-draft')), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the draft card overflowed');
    for (final key in ['chat-draft-send', 'chat-draft-discard']) {
      final action = find.byKey(ValueKey(key));
      expect(action, findsOneWidget, reason: '$key stays on screen');
      expect(
        tester.getBottomLeft(action).dy,
        lessThanOrEqualTo(640),
        reason: '$key is within the viewport',
      );
    }

    await cleanup(tester, db);
  });

  testWidgets('tapping play drives the shared playback controller', (
    tester,
  ) async {
    final db = createTestDatabase();
    final voiceDir = createVoiceDirectory();
    final path = p.join(voiceDir.path, 'memo.m4a');
    File(path).writeAsBytesSync([0, 1, 2]);
    await ChatRepository(db)
        .create('memo text', audioPath: path, transcript: 'memo text');
    final spy = _SpyPlaybackController();
    addTearDown(spy.dispose);

    await boot(
      tester,
      db,
      playback: spy,
      overrides: [
        voiceMemoDirectoryProvider.overrideWith((ref) async => voiceDir.path),
      ],
    );

    await tester.tap(find.byKey(ValueKey('voice-play-$path')));
    await tester.pump();

    expect(spy.toggled, [path]);

    await cleanup(tester, db);
  });

  testWidgets('a failed transcript still sends the memo', (tester) async {
    final db = createTestDatabase();
    final voiceDir = createVoiceDirectory();
    await boot(
      tester,
      db,
      overrides: voiceOverrides(
        voiceDir: voiceDir,
        recorder: _FakeVoiceMemoRecorder(),
        transcriber: _FakeVoiceMemoTranscriber(available: false),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('chat-mic')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byKey(const ValueKey('chat-record-stop')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const ValueKey('chat-draft')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-draft-transcript')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('chat-draft-send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final notes = await ChatRepository(db).getAll();
    expect(notes, hasLength(1));
    expect(notes.single.audioPath, isNotNull);
    expect(notes.single.transcript, isNull);

    await cleanup(tester, db);
  });

  testWidgets('discarding a draft deletes its file and saves nothing', (
    tester,
  ) async {
    final db = createTestDatabase();
    final voiceDir = createVoiceDirectory();
    final recorder = _FakeVoiceMemoRecorder();
    await boot(
      tester,
      db,
      overrides: voiceOverrides(
        voiceDir: voiceDir,
        recorder: recorder,
        transcriber: _FakeVoiceMemoTranscriber(),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('chat-mic')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byKey(const ValueKey('chat-record-stop')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final path = recorder.started.single;
    expect(File(path).existsSync(), isTrue);

    await tester.tap(find.byKey(const ValueKey('chat-draft-discard')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(File(path).existsSync(), isFalse);
    expect(await ChatRepository(db).getAll(), isEmpty);

    await cleanup(tester, db);
  });

  testWidgets('discard cannot delete the audio of an in-flight send', (
    tester,
  ) async {
    final db = createTestDatabase();
    final voiceDir = createVoiceDirectory();
    final recorder = _FakeVoiceMemoRecorder();
    await boot(
      tester,
      db,
      overrides: voiceOverrides(
        voiceDir: voiceDir,
        recorder: recorder,
        transcriber: _FakeVoiceMemoTranscriber(),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('chat-mic')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byKey(const ValueKey('chat-record-stop')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final path = recorder.started.single;
    expect(File(path).existsSync(), isTrue);

    // Send and Discard in the same frame, with no await between them, so the
    // insert is still in flight when Discard runs: discarding now would delete
    // the audio the note being inserted points at. (Awaiting two real taps
    // lets the in-memory insert settle in between and hides the race.)
    final send = tester.widget<M3EButton>(
      find.byKey(const ValueKey('chat-draft-send')),
    );
    final discard = tester.widget<M3EButton>(
      find.byKey(const ValueKey('chat-draft-discard')),
    );
    send.onPressed!();
    discard.onPressed!();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final notes = await ChatRepository(db).getAll();
    expect(notes, hasLength(1));
    expect(notes.single.audioPath, path);
    expect(
      File(path).existsSync(),
      isTrue,
      reason: 'a sent memo must keep its audio',
    );

    await cleanup(tester, db);
  });

  testWidgets('the mic is hidden when voice is unsupported', (tester) async {
    final db = createTestDatabase();
    await boot(
      tester,
      db,
      overrides: [voiceMemoAvailableProvider.overrideWithValue(false)],
    );

    expect(find.byKey(const ValueKey('chat-mic')), findsNothing);

    await cleanup(tester, db);
  });

  testWidgets('a note with a missing audio file shows the transcript only', (
    tester,
  ) async {
    final db = createTestDatabase();
    const missingPath = '/nowhere/gone.m4a';
    await ChatRepository(db)
        .create('', audioPath: missingPath, transcript: 'kept text');

    await boot(tester, db);

    expect(find.text('kept text'), findsOneWidget);
    expect(find.byKey(const ValueKey('voice-play-$missingPath')), findsNothing);
    expect(tester.takeException(), isNull);

    await cleanup(tester, db);
  });

  testWidgets('deleting a voice note keeps its file for undo', (tester) async {
    final db = createTestDatabase();
    final voiceDir = createVoiceDirectory();
    final path = p.join(voiceDir.path, 'memo.m4a');
    File(path).writeAsBytesSync([0, 1, 2, 3]);
    await ChatRepository(db)
        .create('memo text', audioPath: path, transcript: 'memo text');

    await boot(
      tester,
      db,
      overrides: [
        voiceMemoDirectoryProvider.overrideWith((ref) async => voiceDir.path),
      ],
    );

    expect(find.byKey(ValueKey('voice-play-$path')), findsOneWidget);

    await tester.longPress(find.text('memo text'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('chat-action-delete')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.widgetWithText(M3EButton, 'Delete').last);
    // The snackbar is inserted at the end of the first pump; a second one
    // finishes its slide-in so the action is tappable.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      File(path).existsSync(),
      isTrue,
      reason: 'deleting a note must keep its audio for undo',
    );

    await tester.tap(find.text('Undo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byKey(ValueKey('voice-play-$path')), findsOneWidget);
    expect(File(path).existsSync(), isTrue);

    await cleanup(tester, db);
  });
}
