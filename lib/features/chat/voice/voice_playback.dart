import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

/// One shared audio player for every voice memo in the chat stream.
///
/// Only one memo plays at a time: starting another stops the previous one.
/// The controller is a [ChangeNotifier] so widgets can react to *which* path
/// is loaded, while the player's streams drive play state and progress.
class VoicePlaybackController extends ChangeNotifier {
  VoicePlaybackController({AudioPlayer? player})
    : _player = player ?? AudioPlayer();

  final AudioPlayer _player;
  String? _playingPath;

  /// The memo currently loaded in the shared player, or null when idle.
  String? get playingPath => _playingPath;

  /// Whether the loaded memo is actually producing sound.
  Stream<bool> get playingStream => _player.playingStream;

  /// Playback position of the loaded memo.
  Stream<Duration> get positionStream => _player.positionStream;

  /// Total duration once the loaded memo is ready.
  Stream<Duration?> get durationStream => _player.durationStream;

  /// Plays [path], or pauses/resumes it when it is already loaded.
  ///
  /// Starting a different memo stops the previous one first so two memos can
  /// never overlap.
  Future<void> toggle(String path) async {
    if (_playingPath == path) {
      if (_player.playing) {
        await _player.pause();
        return;
      }
      if (_player.processingState == ProcessingState.completed) {
        await _player.seek(Duration.zero);
      }
      await _player.play();
      return;
    }

    _playingPath = path;
    notifyListeners();
    try {
      await _player.stop();
      await _player.setFilePath(path);
      await _player.play();
    } catch (_) {
      // A missing or unreadable file leaves the player idle instead of
      // crashing the chat stream.
      _playingPath = null;
      notifyListeners();
    }
  }

  /// Stops playback and clears the loaded memo.
  Future<void> stop() async {
    if (_playingPath == null) return;
    _playingPath = null;
    notifyListeners();
    await _player.stop();
  }

  @override
  void dispose() {
    unawaited(_player.dispose());
    super.dispose();
  }
}

/// The single playback controller shared by every voice-memo player widget.
final voicePlaybackProvider = Provider<VoicePlaybackController>((ref) {
  final controller = VoicePlaybackController();
  ref.onDispose(controller.dispose);
  return controller;
});
