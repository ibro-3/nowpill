import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/db/app_database.dart';
import '../../data/repositories/providers.dart';
import 'chat_view_model.dart';
import 'voice/voice_memo_service.dart';

/// All chat notes, newest first. Hand-written because riverpod_generator
/// cannot resolve Drift's part-file row classes (see m3e_spike_decision.md).
final allChatNotesProvider = StreamProvider<List<ChatNote>>((ref) {
  return ref.watch(chatRepositoryProvider).watchAll();
});

/// Day-grouped stream derived from the reactive note list.
final chatViewModelProvider = Provider<ChatViewModel>((ref) {
  return computeChatViewModel(
    ref.watch(allChatNotesProvider).value ?? const [],
  );
});

/// The microphone recorder behind voice memos.
///
/// Widget tests override this with a fake so no platform channel is touched.
final voiceMemoRecorderProvider = Provider<VoiceMemoRecorder>((ref) {
  return RecordVoiceMemoRecorder();
});

/// The on-device speech transcriber behind voice memos.
///
/// Widget tests override this with a fake so no platform channel is touched.
final voiceMemoTranscriberProvider = Provider<VoiceMemoTranscriber>((ref) {
  return SpeechVoiceMemoTranscriber();
});

/// Whether the mic is offered in the composer.
///
/// Reads [voiceMemoSupported]; widget tests override it instead of faking a
/// target platform.
final voiceMemoAvailableProvider = Provider<bool>(
  (ref) => voiceMemoSupported,
);

/// The device-local folder that holds voice-memo audio files.
///
/// Resolved lazily so widget tests can override it with a temp directory.
final voiceMemoDirectoryProvider = FutureProvider<String>((ref) async {
  final documents = await getApplicationDocumentsDirectory();
  return p.join(documents.path, 'voice');
});
