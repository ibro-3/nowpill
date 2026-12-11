import 'package:flutter/foundation.dart';
import 'package:record/record.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Whether the mic UI is offered on this platform.
bool get voiceMemoSupported =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// Thin seam over microphone capture so voice-memo UI can be tested with
/// fakes and never touches a platform channel in widget tests.
abstract interface class VoiceMemoRecorder {
  /// Requests (or checks) microphone access.
  Future<bool> ensurePermission();

  /// Starts recording to [path].
  Future<void> start(String path);

  /// Stops and keeps what was recorded so far.
  Future<void> stop();

  /// Stops and discards the recording.
  Future<void> cancel();
}

/// Thin seam over speech recognition so the transcript can be faked.
abstract interface class VoiceMemoTranscriber {
  /// Prepares the on-device recognizer. Returns false when unavailable.
  Future<bool> initialize();

  /// Starts listening, reporting partial and final text through [onResult].
  Future<void> start(void Function(String text, bool isFinal) onResult);

  /// Stops listening; the recognizer delivers a final result.
  Future<void> stop();
}

/// Records a voice memo with the `record` plugin as an AAC-LC m4a file.
class RecordVoiceMemoRecorder implements VoiceMemoRecorder {
  RecordVoiceMemoRecorder({AudioRecorder? recorder})
    : _recorder = recorder ?? AudioRecorder();

  final AudioRecorder _recorder;

  @override
  Future<bool> ensurePermission() => _recorder.hasPermission();

  @override
  Future<void> start(String path) {
    return _recorder.start(
      const RecordConfig(encoder: AudioEncoder.aacLc),
      path: path,
    );
  }

  @override
  Future<void> stop() async {
    await _recorder.stop();
  }

  @override
  Future<void> cancel() => _recorder.cancel();
}

/// Transcribes a voice memo with `speech_to_text`, preferring on-device
/// recognition so audio never leaves the phone.
class SpeechVoiceMemoTranscriber implements VoiceMemoTranscriber {
  SpeechVoiceMemoTranscriber({SpeechToText? speech})
    : _speech = speech ?? SpeechToText();

  final SpeechToText _speech;

  @override
  Future<bool> initialize() => _speech.initialize();

  @override
  Future<void> start(void Function(String text, bool isFinal) onResult) {
    return _speech.listen(
      onResult: (result) =>
          onResult(result.recognizedWords, result.finalResult),
      listenOptions: SpeechListenOptions(onDevice: true, partialResults: true),
    );
  }

  @override
  Future<void> stop() => _speech.stop();
}
