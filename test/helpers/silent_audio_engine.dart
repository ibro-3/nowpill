import 'package:just_audio/just_audio.dart';
import 'package:nowpill/features/chat/voice/voice_playback.dart';

/// A no-op [AudioEngine] so playback controllers in widget tests never
/// construct (or touch) a real just_audio player.
class SilentAudioEngine implements AudioEngine {
  @override
  bool get playing => false;

  @override
  ProcessingState get processingState => ProcessingState.idle;

  @override
  Stream<bool> get playingStream => const Stream<bool>.empty();

  @override
  Stream<Duration> get positionStream => const Stream<Duration>.empty();

  @override
  Stream<Duration?> get durationStream => const Stream<Duration?>.empty();

  @override
  Future<void> setFilePath(String path) async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}
