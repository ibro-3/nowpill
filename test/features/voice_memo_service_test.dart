import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/features/chat/chat_providers.dart';
import 'package:nowpill/features/chat/voice/voice_memo_service.dart';

class _FakeVoiceMemoRecorder implements VoiceMemoRecorder {
  final calls = <String>[];
  bool permission = true;

  @override
  Future<bool> ensurePermission() async {
    calls.add('ensurePermission');
    return permission;
  }

  @override
  Future<void> start(String path) async {
    calls.add('start:$path');
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
  }

  @override
  Future<void> cancel() async {
    calls.add('cancel');
  }
}

class _FakeVoiceMemoTranscriber implements VoiceMemoTranscriber {
  final calls = <String>[];
  void Function(String text, bool isFinal)? onResult;

  @override
  Future<bool> initialize() async {
    calls.add('initialize');
    return true;
  }

  @override
  Future<void> start(void Function(String text, bool isFinal) onResult) async {
    calls.add('start');
    this.onResult = onResult;
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
  }
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('voiceMemoSupported is false on web and true on Android', () {
    // kIsWeb is a compile-time constant, so the web case can only be asserted
    // in a web build; the Linux case covers the non-mobile branch here.
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(voiceMemoSupported, isTrue);

    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(voiceMemoSupported, isTrue);

    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    expect(voiceMemoSupported, isFalse);
  });

  testWidgets('fake recorder start/stop is driven through the provider', (
    tester,
  ) async {
    final fake = _FakeVoiceMemoRecorder();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [voiceMemoRecorderProvider.overrideWithValue(fake)],
        child: const SizedBox.shrink(),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SizedBox)),
    );

    final recorder = container.read(voiceMemoRecorderProvider);
    expect(await recorder.ensurePermission(), isTrue);
    await recorder.start('p');
    await recorder.stop();

    expect(fake.calls, ['ensurePermission', 'start:p', 'stop']);
  });

  testWidgets('fake transcriber initialize/start/stop is driven through the '
      'provider', (tester) async {
    final fake = _FakeVoiceMemoTranscriber();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [voiceMemoTranscriberProvider.overrideWithValue(fake)],
        child: const SizedBox.shrink(),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SizedBox)),
    );

    final transcriber = container.read(voiceMemoTranscriberProvider);
    expect(await transcriber.initialize(), isTrue);
    String? heard;
    bool? finalFlag;
    await transcriber.start((text, isFinal) {
      heard = text;
      finalFlag = isFinal;
    });
    fake.onResult?.call('hello', true);
    await transcriber.stop();

    expect(heard, 'hello');
    expect(finalFlag, isTrue);
    expect(fake.calls, ['initialize', 'start', 'stop']);
  });
}
