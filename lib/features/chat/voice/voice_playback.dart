import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

/// The slice of just_audio's [AudioPlayer] the controller depends on.
///
/// Keeping it behind an interface lets tests script playback without a
/// platform channel, and without mocking just_audio itself.
abstract interface class AudioEngine {
  bool get playing;
  ProcessingState get processingState;
  Stream<bool> get playingStream;
  Stream<Duration> get positionStream;
  Stream<Duration?> get durationStream;
  Future<void> setFilePath(String path);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> stop();
  Future<void> dispose();
}

/// [AudioEngine] backed by just_audio's real [AudioPlayer].
class JustAudioEngine implements AudioEngine {
  JustAudioEngine([AudioPlayer? player]) : _player = player ?? AudioPlayer();

  final AudioPlayer _player;

  @override
  bool get playing => _player.playing;

  @override
  ProcessingState get processingState => _player.processingState;

  @override
  Stream<bool> get playingStream => _player.playingStream;

  @override
  Stream<Duration> get positionStream => _player.positionStream;

  @override
  Stream<Duration?> get durationStream => _player.durationStream;

  @override
  Future<void> setFilePath(String path) async {
    await _player.setFilePath(path);
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> dispose() => _player.dispose();
}

/// One shared audio player for every voice memo in the chat stream.
///
/// Only one memo plays at a time: starting another stops the previous one.
/// The controller is a [ChangeNotifier] so widgets can react to *which* path
/// is loaded, while the player's streams drive play state and progress.
///
/// Player commands are serialized through a queue: overlapping taps can no
/// longer interleave and leave the widget state and the player disagreeing.
class VoicePlaybackController extends ChangeNotifier {
  VoicePlaybackController({AudioEngine? engine})
    : _engine = engine ?? JustAudioEngine();

  final AudioEngine _engine;

  /// Upper bound for reading a single value from an engine stream.
  static const _streamTimeout = Duration(seconds: 2);

  /// Serializes player commands so the last requested action always wins.
  Future<void> _queue = Future<void>.value();

  /// Durations probed once per path, shared by every memo widget.
  final Map<String, Duration> _durations = {};

  /// Probes in flight, so a rebuild cannot load the same file twice.
  final Map<String, Future<Duration?>> _probes = {};

  String? _playingPath;
  bool _disposed = false;

  /// The memo currently loaded in the shared player, or null when idle.
  String? get playingPath => _playingPath;

  /// Whether the loaded memo is actually producing sound.
  Stream<bool> get playingStream => _engine.playingStream;

  /// Playback position of the loaded memo.
  Stream<Duration> get positionStream => _engine.positionStream;

  /// Total duration once the loaded memo is ready.
  Stream<Duration?> get durationStream => _engine.durationStream;

  /// The cached duration of [path], or null while it has never been probed.
  Duration? knownDuration(String path) => _durations[path];

  /// Plays [path], or pauses/resumes it when it is already loaded.
  ///
  /// Starting a different memo stops the previous one first so two memos can
  /// never overlap.
  Future<void> toggle(String path) => _enqueue(() => _toggle(path));

  /// Stops playback and clears the loaded memo.
  Future<void> stop() => _enqueue(_stop);

  /// Seeks the loaded memo to [fraction] (0..1) of its duration.
  ///
  /// Does nothing when [path] is not the memo currently loaded.
  Future<void> seek(String path, double fraction) =>
      _enqueue(() => _seek(path, fraction));

  /// Loads [path] once to learn its duration, then serves it from the cache.
  ///
  /// Probing uses the shared player only while it is idle, so playing audio is
  /// never interrupted; a memo probed during playback is retried later.
  Future<Duration?> probeDuration(String path) {
    final cached = _durations[path];
    if (cached != null) return Future.value(cached);
    return _probes.putIfAbsent(
      path,
      () => _runProbe(path).whenComplete(() {
        _probes.remove(path);
      }),
    );
  }

  Future<Duration?> _runProbe(String path) => _enqueue(() async {
    if (_disposed || _playingPath != null) return _durations[path];
    final cached = _durations[path];
    if (cached != null) return cached;
    try {
      await _engine.setFilePath(path);
      final duration = await _readDuration();
      if (duration != null && duration > Duration.zero) {
        _durations[path] = duration;
        _notify();
        return duration;
      }
    } catch (_) {
      // A missing or unreadable file simply has no known duration.
    }
    return null;
  });

  /// The next duration the engine reports, or null when it never emits.
  ///
  /// Bounded by [_streamTimeout] so a broken stream cannot stall the queue.
  Future<Duration?> _readDuration() async {
    try {
      return await _engine.durationStream.first.timeout(_streamTimeout);
    } catch (_) {
      return null;
    }
  }

  Future<void> _toggle(String path) async {
    if (_playingPath == path) {
      try {
        if (_engine.playing) {
          await _engine.pause();
          return;
        }
        if (_engine.processingState == ProcessingState.completed) {
          await _engine.seek(Duration.zero);
        }
      } catch (_) {
        // A released player can fail to pause or rewind; leave playback as it
        // was rather than letting the error escape the queue unhandled.
        return;
      }
      _play(path);
      return;
    }

    _playingPath = path;
    _notify();
    try {
      await _engine.stop();
      await _engine.setFilePath(path);
      _play(path);
    } catch (_) {
      // A missing or unreadable file leaves the player idle instead of
      // crashing the chat stream.
      _playingPath = null;
      _notify();
    }
  }

  Future<void> _stop() async {
    if (_playingPath == null) return;
    _playingPath = null;
    _notify();
    try {
      await _engine.stop();
    } catch (_) {
      // The player may already be gone; there is nothing left to stop.
    }
  }

  Future<void> _seek(String path, double fraction) async {
    if (_playingPath != path) return;
    // A memo first shown while another one played was never probed, yet the
    // widget renders the live duration and a seekable bar: fall back to the
    // duration the engine reports right now instead of silently doing nothing.
    final total = _durations[path] ?? await _readDuration();
    if (total == null || total <= Duration.zero) return;
    _durations[path] = total;
    try {
      await _engine.seek(total * fraction.clamp(0.0, 1.0));
    } catch (_) {
      // A failed seek leaves playback where it was.
    }
  }

  /// Starts playback without waiting for it to finish.
  ///
  /// just_audio's `play` future only completes when playback stops, so
  /// awaiting it inside the queue would block every later command.
  void _play(String path) {
    unawaited(
      _engine.play().catchError((Object _) {
        if (_playingPath != path) return;
        _playingPath = null;
        _notify();
      }),
    );
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_engine.dispose());
    super.dispose();
  }
}

/// The single playback controller shared by every voice-memo player widget.
final voicePlaybackProvider = Provider<VoicePlaybackController>((ref) {
  final controller = VoicePlaybackController();
  ref.onDispose(controller.dispose);
  return controller;
});
