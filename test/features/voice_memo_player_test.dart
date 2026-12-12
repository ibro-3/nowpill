import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/features/chat/voice/voice_playback.dart';
import 'package:nowpill/features/chat/widgets/voice_memo_player.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_localizations.dart';

/// A scripted [AudioEngine] so playback can be tested without a platform
/// channel. Streams replay their current value on listen like just_audio's
/// subjects do.
class _FakeAudioEngine implements AudioEngine {
  _FakeAudioEngine({this.durations = const {}});

  final Map<String, Duration> durations;

  /// A load of a gated path stays pending until the test completes it.
  final Map<String, Completer<void>> loadGates = {};

  final List<String> loads = [];
  final List<String> played = [];
  final List<Duration> seeks = [];

  /// When set, the matching command fails like a released player would.
  bool failPause = false;
  bool failSeek = false;

  final _playingEvents = StreamController<bool>.broadcast();
  final _positionEvents = StreamController<Duration>.broadcast();
  final _durationEvents = StreamController<Duration?>.broadcast();

  bool _playing = false;
  ProcessingState _processingState = ProcessingState.idle;
  Duration? _duration;
  Duration _position = Duration.zero;
  String? loadedPath;

  @override
  bool get playing => _playing;

  @override
  ProcessingState get processingState => _processingState;

  @override
  Stream<bool> get playingStream =>
      _replay(() => _playing, _playingEvents.stream);

  @override
  Stream<Duration> get positionStream =>
      _replay(() => _position, _positionEvents.stream);

  @override
  Stream<Duration?> get durationStream =>
      _replay(() => _duration, _durationEvents.stream);

  @override
  Future<void> setFilePath(String path) async {
    loads.add(path);
    loadedPath = path;
    await loadGates[path]?.future;
    _duration = durations[path];
    _durationEvents.add(_duration);
  }

  @override
  Future<void> play() async {
    played.add(loadedPath ?? '');
    _playing = true;
    _playingEvents.add(true);
  }

  @override
  Future<void> pause() async {
    if (failPause) throw StateError('player released');
    _playing = false;
    _playingEvents.add(false);
  }

  @override
  Future<void> seek(Duration position) async {
    if (failSeek) throw StateError('player released');
    _position = position;
    seeks.add(position);
    _positionEvents.add(position);
  }

  /// Marks the loaded memo as played to the end, like just_audio does.
  void finish() {
    _playing = false;
    _processingState = ProcessingState.completed;
  }

  @override
  Future<void> stop() async {
    _playing = false;
    _processingState = ProcessingState.idle;
    _playingEvents.add(false);
  }

  @override
  Future<void> dispose() async {
    await _playingEvents.close();
    await _positionEvents.close();
    await _durationEvents.close();
  }

  Stream<T> _replay<T>(T Function() current, Stream<T> live) async* {
    yield current();
    yield* live;
  }
}

Widget _wrap(VoicePlaybackController controller, List<Widget> children) {
  return ProviderScope(
    overrides: [voicePlaybackProvider.overrideWithValue(controller)],
    child: MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: M3ETheme(
        data: M3EThemeData.light(),
        child: Scaffold(body: Column(children: children)),
      ),
    ),
  );
}

void main() {
  test('overlapping toggles end with the last requested path', () async {
    final engine = _FakeAudioEngine();
    final gate = Completer<void>();
    engine.loadGates['/memo/a.m4a'] = gate;
    final controller = VoicePlaybackController(engine: engine);
    addTearDown(controller.dispose);

    // The first load is still pending when the second toggle arrives: the
    // queue must let b run last instead of a's stale load winning.
    final first = controller.toggle('/memo/a.m4a');
    final second = controller.toggle('/memo/b.m4a');
    gate.complete();
    await first;
    await second;

    expect(controller.playingPath, '/memo/b.m4a');
    expect(engine.played.last, '/memo/b.m4a');
  });

  test('a failing pause is caught instead of escaping the queue', () async {
    final engine = _FakeAudioEngine();
    final controller = VoicePlaybackController(engine: engine);
    addTearDown(controller.dispose);

    await controller.toggle('/memo/a.m4a');
    engine.failPause = true;
    await controller.toggle('/memo/a.m4a');

    expect(controller.playingPath, '/memo/a.m4a');
  });

  test('a failing rewind at the end is caught', () async {
    final engine = _FakeAudioEngine();
    final controller = VoicePlaybackController(engine: engine);
    addTearDown(controller.dispose);

    await controller.toggle('/memo/a.m4a');
    engine.finish();
    engine.failSeek = true;
    await controller.toggle('/memo/a.m4a');

    expect(
      engine.played,
      hasLength(1),
      reason: 'a failed rewind must not restart playback',
    );
  });

  test('probeDuration loads a memo once and caches its duration', () async {
    final engine = _FakeAudioEngine(
      durations: {'/memo/a.m4a': const Duration(seconds: 30)},
    );
    final controller = VoicePlaybackController(engine: engine);
    addTearDown(controller.dispose);

    expect(
      await controller.probeDuration('/memo/a.m4a'),
      const Duration(seconds: 30),
    );
    expect(
      await controller.probeDuration('/memo/a.m4a'),
      const Duration(seconds: 30),
    );

    expect(
      controller.knownDuration('/memo/a.m4a'),
      const Duration(seconds: 30),
    );
    expect(
      engine.loads.where((path) => path == '/memo/a.m4a'),
      hasLength(1),
      reason: 'a cached duration must not reload the file',
    );
  });

  test('seek only moves the loaded memo', () async {
    final engine = _FakeAudioEngine(
      durations: {'/memo/a.m4a': const Duration(seconds: 100)},
    );
    final controller = VoicePlaybackController(engine: engine);
    addTearDown(controller.dispose);

    await controller.probeDuration('/memo/a.m4a');
    await controller.seek('/memo/b.m4a', 0.5);
    expect(engine.seeks, isEmpty, reason: 'an inactive memo cannot be sought');

    await controller.toggle('/memo/a.m4a');
    await controller.seek('/memo/a.m4a', 0.25);
    expect(engine.seeks.single, const Duration(seconds: 25));
  });

  test('seek uses the live duration when the memo was never probed', () async {
    final engine = _FakeAudioEngine(
      durations: {'/memo/a.m4a': const Duration(seconds: 100)},
    );
    final controller = VoicePlaybackController(engine: engine);
    addTearDown(controller.dispose);

    await controller.toggle('/memo/a.m4a');
    expect(
      controller.knownDuration('/memo/a.m4a'),
      isNull,
      reason: 'no probe ran for this memo',
    );

    await controller.seek('/memo/a.m4a', 0.25);
    expect(engine.seeks.single, const Duration(seconds: 25));
  });

  testWidgets('an inactive memo shows its probed duration, not 0:00', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('nowpill-voice-widget');
    addTearDown(() => dir.deleteSync(recursive: true));
    final first = p.join(dir.path, 'first.m4a');
    final second = p.join(dir.path, 'second.m4a');
    File(first).writeAsBytesSync([0]);
    File(second).writeAsBytesSync([0]);

    final engine = _FakeAudioEngine(
      durations: {
        first: const Duration(seconds: 30),
        second: const Duration(minutes: 1, seconds: 5),
      },
    );
    final controller = VoicePlaybackController(engine: engine);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _wrap(controller, [
        VoiceMemoPlayer(path: first),
        VoiceMemoPlayer(path: second),
      ]),
    );
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byKey(ValueKey('voice-play-$first')));
    await tester.pump();
    await tester.pump();

    expect(find.text('0:30'), findsOneWidget, reason: 'the active memo');
    expect(find.text('1:05'), findsOneWidget, reason: 'the inactive memo');
    expect(find.text('0:00'), findsNothing);
  });

  testWidgets('tapping the progress bar seeks the loaded memo', (tester) async {
    final dir = Directory.systemTemp.createTempSync('nowpill-voice-seek');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = p.join(dir.path, 'memo.m4a');
    File(path).writeAsBytesSync([0]);

    final engine = _FakeAudioEngine(
      durations: {path: const Duration(seconds: 100)},
    );
    final controller = VoicePlaybackController(engine: engine);
    addTearDown(controller.dispose);

    await tester.pumpWidget(_wrap(controller, [VoiceMemoPlayer(path: path)]));
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byKey(ValueKey('voice-play-$path')));
    await tester.pump();
    await tester.pump();

    final bar = tester.getRect(find.byKey(ValueKey('voice-seek-$path')));
    await tester.tapAt(Offset(bar.left + bar.width * 0.25, bar.center.dy));
    await tester.pump();

    expect(engine.seeks.single, const Duration(seconds: 25));
  });
}
