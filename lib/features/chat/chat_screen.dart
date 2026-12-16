import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../core/layout/window_size_builder.dart';
import '../../core/motion/motion_scheme_provider.dart';
import '../../core/motion/spring_entrance.dart';
import '../../core/platform/link_launcher.dart';
import '../../core/time/now_provider.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/providers.dart';
import '../../domain/chat_links.dart';
import '../../l10n/generated/app_localizations.dart';
import '../shell/feature_placeholders.dart';
import '../undo/undo_snackbar.dart';
import 'chat_providers.dart';
import 'chat_view_model.dart';
import 'voice/voice_playback.dart';
import 'widgets/chat_composer.dart';
import 'widgets/chat_date_heading.dart';
import 'widgets/chat_empty_state.dart';
import 'widgets/note_card.dart';
import 'widgets/voice_memo_player.dart';
import 'widgets/voice_recorder_bar.dart';

enum _NoteAction { reply, copy, delete }

/// Personal chat: a private, offline stream of notes to yourself.
///
/// The composer is the only creation affordance — no FAB competes with it.
/// Notes run oldest-first as trailing-aligned bubbles, newest beside the
/// composer, and long-press opens Reply/Delete instead of crowding the bubble.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({this.autoFocusCompose = false, super.key});

  /// Focus the composer on first frame (used by the FAB menu's New note).
  final bool autoFocusCompose;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _bubbleKeys = <String, GlobalKey>{};
  bool _hasText = false;
  ChatNote? _replyTo;
  String? _highlightedUuid;
  Timer? _highlightTimer;
  bool _didInitialScroll = false;

  /// Scroll extent captured when a page of older notes was requested, so the
  /// viewport can stay on the same note once they arrive.
  double? _loadAnchor;

  /// The stopped recording waiting for Send or Discard.
  _VoiceDraft? _draft;

  /// A draft send is in flight; a second tap must not insert it twice.
  bool _sendingDraft = false;
  bool _recording = false;
  bool _startingRecording = false;
  bool _stoppingRecording = false;

  /// Invalidates a transcriber start that is still awaiting initialize: a
  /// stale generation never opens the recognizer after Stop or Cancel.
  int _transcriberGeneration = 0;

  /// The chat branch's ticker mode; disabled while another tab is on stage.
  ValueListenable<TickerModeData>? _tickerMode;

  /// The file the recorder is opening, before [_recordingPath] can be set.
  String? _openingVoicePath;
  String? _recordingPath;
  String _partialTranscript = '';

  @override
  void initState() {
    super.initState();
    // The M3E clear affordance empties the controller directly, so track text
    // through the listener rather than relying only on onChanged callbacks.
    _controller.addListener(() {
      final hasText = _controller.text.trim().isNotEmpty;
      if (hasText != _hasText && mounted) setState(() => _hasText = hasText);
    });
    _didInitialScroll = ref.read(chatHistoryNotesProvider).hasValue;
    _scroll.addListener(_maybeLoadOlder);
    _scheduleScrollToBottom(animate: false);
    // Voice audio is device-local and never deleted with a note (undo must
    // restore a playable memo), so orphaned files are swept on load.
    unawaited(_sweepVoiceFiles());
    if (widget.autoFocusCompose) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The shell keeps this branch alive in an IndexedStack, so dispose never
    // runs on a tab switch; TickerMode going false is the signal that the
    // chat left the stage and a live mic must not keep recording offstage.
    // getValuesNotifier is the non-deprecated form of getNotifier.
    final tickerMode = TickerMode.getValuesNotifier(context);
    if (identical(tickerMode, _tickerMode)) return;
    _tickerMode?.removeListener(_onTickerModeChanged);
    _tickerMode = tickerMode;
    tickerMode.addListener(_onTickerModeChanged);
  }

  void _onTickerModeChanged() {
    if ((_tickerMode?.value.enabled ?? true) || !_recording) return;
    unawaited(_cancelRecording());
  }

  @override
  void dispose() {
    _tickerMode?.removeListener(_onTickerModeChanged);
    if (_recording) {
      final path = _recordingPath;
      try {
        unawaited(
          ref.read(voiceMemoRecorderProvider).cancel().catchError((_) {}),
        );
        unawaited(
          ref.read(voiceMemoTranscriberProvider).stop().catchError((_) {}),
        );
        if (path != null) _deleteVoiceFile(path);
      } catch (_) {
        // The provider container may already be tearing down.
      }
    }
    // The playback provider is app-scoped; leaving the chat stops the audio.
    try {
      if (ref.read(voicePlaybackProvider.exists)) {
        unawaited(ref.read(voicePlaybackProvider).stop());
      }
    } catch (_) {
      // The provider container may already be tearing down.
    }
    _highlightTimer?.cancel();
    _controller.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _reduceMotion =>
      MotionScope.of(context).reduced ||
      (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  void _scheduleScrollToBottom({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToBottom(animate: animate);
    });
  }

  void _scrollToBottom({bool animate = true}) {
    if (!_scroll.hasClients) return;
    final target = _scroll.position.maxScrollExtent;
    if (animate && !_reduceMotion) {
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    } else {
      _scroll.jumpTo(target);
    }
  }

  Future<void> _send() async {
    final text = _controller.text;
    if (text.trim().isEmpty) return;
    final replyTo = _replyTo;
    await ref
        .read(chatRepositoryProvider)
        .create(text, parentUuid: replyTo?.uuid);
    _controller.clear();
    _focus.unfocus();
    if (!mounted) return;
    setState(() => _replyTo = null);
    _scheduleScrollToBottom();
  }

  /// Deletes a voice file, ignoring one that is already gone or locked.
  void _deleteVoiceFile(String path) {
    try {
      final file = File(path);
      if (file.existsSync()) file.deleteSync();
    } catch (_) {
      // A file in use elsewhere stays; the next chat load sweeps it.
    }
  }

  /// Removes voice files that no note references any more.
  ///
  /// Deleting a note deliberately keeps its audio for the undo window, so
  /// this only runs when the chat opens. The sweep races a recording the user
  /// starts while it is still listing files, so anything touched after the
  /// sweep began (or still in flight) is left alone.
  Future<void> _sweepVoiceFiles() async {
    final sweepStart = DateTime.now();
    try {
      final directoryPath = await ref.read(voiceMemoDirectoryProvider.future);
      final directory = Directory(directoryPath);
      if (!directory.existsSync()) return;
      final notes = await ref.read(chatRepositoryProvider).getAll();
      final referenced = <String>{
        for (final note in notes)
          if (note.audioPath != null) note.audioPath!,
      };
      for (final entity in directory.listSync()) {
        if (entity is! File || referenced.contains(entity.path)) continue;
        if (entity.path == _openingVoicePath ||
            entity.path == _recordingPath ||
            entity.path == _draft?.path) {
          continue;
        }
        try {
          if (!entity.statSync().modified.isBefore(sweepStart)) continue;
          entity.deleteSync();
        } catch (_) {
          // Leave it for the next load rather than failing the sweep.
        }
      }
    } catch (_) {
      // No voice folder (or no path provider): the chat still works.
    }
  }

  /// Starts a recording, first confirming when one would replace a draft.
  Future<void> _onMicTap() async {
    if (_draft != null) {
      final replace = await _confirmReplaceDraft();
      if (!replace || !mounted) return;
    }
    await _startRecording();
  }

  /// Asks before a new recording throws away the pending voice draft.
  Future<bool> _confirmReplaceDraft() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await M3EDialog.show<bool>(
      context,
      dialog: M3EDialog(
        title: l10n.voiceDiscardDraftTitle,
        actions: [
          M3EButton(
            style: M3EButtonStyle.text,
            onPressed: () =>
                Navigator.of(context, rootNavigator: true).pop(false),
            label: Text(l10n.cancel),
          ),
          M3EButton(
            style: M3EButtonStyle.text,
            onPressed: () =>
                Navigator.of(context, rootNavigator: true).pop(true),
            label: Text(l10n.voiceDiscard),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return false;
    await _discardDraft();
    return true;
  }

  Future<void> _startRecording() async {
    // A draft owns the composer until it is sent or discarded.
    if (_recording || _startingRecording || _draft != null) return;
    // Set before the first await: a second tap must not open a second mic.
    setState(() => _startingRecording = true);
    final recorder = ref.read(voiceMemoRecorderProvider);
    final l10n = AppLocalizations.of(context);
    String? path;
    try {
      final allowed = await recorder.ensurePermission();
      if (!allowed) {
        if (mounted) {
          M3ESnackbar.show(context, message: l10n.voicePermissionDenied);
        }
        return;
      }
      if (!mounted) return;
      final directoryPath = await ref.read(voiceMemoDirectoryProvider.future);
      if (!mounted) return;
      Directory(directoryPath).createSync(recursive: true);
      path = p.join(directoryPath, '${const Uuid().v4()}.m4a');
      // Recording over a playing memo would mix the two; stop it first.
      try {
        await ref.read(voicePlaybackProvider).stop();
      } catch (_) {
        // The player may already be gone.
      }
      _openingVoicePath = path;
      await recorder.start(path);
      _openingVoicePath = null;
      if (!mounted) {
        // The screen left while the mic opened: stop and drop the file.
        try {
          await recorder.cancel();
        } catch (_) {
          // Nothing to cancel.
        }
        _deleteVoiceFile(path);
        return;
      }
      if (!(_tickerMode?.value.enabled ?? true)) {
        // The branch left the stage while the mic was opening, so the
        // TickerMode listener could not cancel: _recording was not set yet.
        // Never keep a recording running where its UI cannot be seen.
        try {
          await recorder.cancel();
        } catch (_) {
          // Nothing to cancel.
        }
        _deleteVoiceFile(path);
        return;
      }
      setState(() {
        _recording = true;
        _recordingPath = path;
        _partialTranscript = '';
      });
    } catch (_) {
      // A failed start must never leave the mic recording with no UI.
      _openingVoicePath = null;
      final failedPath = path;
      if (failedPath != null) {
        try {
          await recorder.cancel();
        } catch (_) {
          // Nothing to cancel.
        }
        _deleteVoiceFile(failedPath);
      }
      if (mounted) {
        M3ESnackbar.show(
          context,
          message: AppLocalizations.of(context).voiceRecordFailed,
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _startingRecording = false);
    }

    // Transcription runs next to recording, best effort: a memo with no
    // transcript is still a usable memo.
    try {
      final transcriber = ref.read(voiceMemoTranscriberProvider);
      // initialize() can outlive the recording: Stop or Cancel bumps the
      // generation while this await is pending, and then start must not run.
      final generation = ++_transcriberGeneration;
      final ready = await transcriber.initialize();
      if (!ready ||
          !mounted ||
          !_recording ||
          generation != _transcriberGeneration) {
        return;
      }
      await transcriber.start((text, isFinal) {
        if (!mounted || !_recording) return;
        setState(() => _partialTranscript = text);
      });
    } catch (_) {
      // The recorder keeps going; the draft simply has no subtext.
    }
  }

  Future<void> _stopRecording() async {
    final path = _recordingPath;
    if (path == null || _stoppingRecording) return;
    _stoppingRecording = true;
    // Invalidate any transcriber initialize still in flight from the start:
    // when it settles it must not start listening again after Stop.
    _transcriberGeneration++;
    try {
      await ref.read(voiceMemoRecorderProvider).stop();
    } catch (_) {
      // Keep whatever the fake or device wrote.
    }
    try {
      // The final speech result can arrive while this future settles.
      await ref.read(voiceMemoTranscriberProvider).stop();
    } catch (_) {
      // Transcription is optional.
    }
    _stoppingRecording = false;
    if (!mounted) return;
    setState(() {
      _recording = false;
      _recordingPath = null;
      _draft = _VoiceDraft(path: path, transcript: _partialTranscript.trim());
      _partialTranscript = '';
    });
  }

  Future<void> _cancelRecording() async {
    // Cancel during Stop would delete the file and then Stop would still
    // build a draft pointing at it.
    if (_stoppingRecording) return;
    // Same race as Stop: a pending initialize must not start after Cancel.
    _transcriberGeneration++;
    final path = _recordingPath;
    setState(() {
      _recording = false;
      _recordingPath = null;
      _partialTranscript = '';
    });
    try {
      await ref.read(voiceMemoRecorderProvider).cancel();
    } catch (_) {
      // Nothing was recording on the device side.
    }
    try {
      await ref.read(voiceMemoTranscriberProvider).stop();
    } catch (_) {
      // Transcription is optional.
    }
    if (path != null) _deleteVoiceFile(path);
  }

  Future<void> _sendDraft() async {
    if (_sendingDraft) return;
    final draft = _draft;
    if (draft == null) return;
    // Set before the first await: a rapid second tap must not insert twice.
    _sendingDraft = true;
    try {
      await ref
          .read(chatRepositoryProvider)
          .create(
            draft.transcript,
            audioPath: draft.path,
            transcript: draft.transcript,
          );
    } catch (_) {
      // Keep the draft so the memo is not lost; the user can retry.
      if (mounted) {
        M3ESnackbar.show(
          context,
          message: AppLocalizations.of(context).voiceSendFailed,
        );
      }
      return;
    } finally {
      _sendingDraft = false;
    }
    if (!mounted) return;
    setState(() => _draft = null);
    _scheduleScrollToBottom();
  }

  Future<void> _discardDraft() async {
    // Discarding while the insert is in flight would delete the audio the
    // note being saved points at; the draft clears itself once Send settles.
    if (_sendingDraft) return;
    final draft = _draft;
    if (draft == null) return;
    setState(() => _draft = null);
    try {
      await ref.read(voicePlaybackProvider).stop();
    } catch (_) {
      // The player may already be gone with the screen.
    }
    _deleteVoiceFile(draft.path);
  }

  /// Opens detected links in the system browser. Unsupported schemes never
  /// reach here (the parser only emits http/https), and a failed launch is a
  /// low-priority snackbar rather than a blocking dialog.
  Future<void> _openLink(String value) async {
    if (!isOpenableLink(value)) return;
    final uri = Uri.parse(value);
    final opened = await ref.read(linkLauncherProvider).open(uri);
    if (!opened && mounted) {
      M3ESnackbar.show(
        context,
        message: AppLocalizations.of(context).chatLinkError,
      );
    }
  }

  Future<void> _showNoteActions(ChatNote note) async {
    final l10n = AppLocalizations.of(context);
    final action = await M3EBottomSheet.showAdaptive<_NoteAction>(
      context,
      title: l10n.chatNoteActions,
      initialValue: M3EBottomSheetValue.expanded,
      builder: (sheetContext) => Material(
        type: MaterialType.transparency,
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                key: const ValueKey('chat-action-reply'),
                leading: const Icon(M3EIcons.reply),
                title: Text(l10n.chatReply),
                onTap: () => Navigator.of(sheetContext).pop(_NoteAction.reply),
              ),
              ListTile(
                key: const ValueKey('chat-action-copy'),
                leading: const Icon(M3EIcons.content_copy),
                title: Text(l10n.chatCopy),
                onTap: () => Navigator.of(sheetContext).pop(_NoteAction.copy),
              ),
              ListTile(
                key: const ValueKey('chat-action-delete'),
                leading: const Icon(M3EIcons.delete_outlined),
                title: Text(l10n.chatDelete),
                onTap: () => Navigator.of(sheetContext).pop(_NoteAction.delete),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case _NoteAction.reply:
        setState(() => _replyTo = note);
        _focus.requestFocus();
      case _NoteAction.copy:
        await Clipboard.setData(ClipboardData(text: note.body));
        if (mounted) {
          M3ESnackbar.show(context, message: l10n.chatCopied);
        }
      case _NoteAction.delete:
        await _confirmDelete(note);
    }
  }

  Future<void> _confirmDelete(ChatNote note) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await M3EDialog.show<bool>(
      context,
      dialog: M3EDialog(
        title: l10n.chatDeleteTitle,
        content: Text(l10n.chatDeleteBody),
        actions: [
          M3EButton(
            style: M3EButtonStyle.text,
            onPressed: () =>
                Navigator.of(context, rootNavigator: true).pop(false),
            label: Text(l10n.cancel),
          ),
          M3EButton(
            style: M3EButtonStyle.text,
            onPressed: () =>
                Navigator.of(context, rootNavigator: true).pop(true),
            label: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final snapshot = await ref
        .read(chatRepositoryProvider)
        .deleteWithUndo(note.id);
    _bubbleKeys.remove(note.uuid);
    if (!mounted) return;
    if (_replyTo?.uuid == note.uuid) setState(() => _replyTo = null);
    showDeleteUndo(context, ref, snapshot);
  }

  GlobalKey _bubbleKey(String uuid) =>
      _bubbleKeys.putIfAbsent(uuid, GlobalKey.new);

  /// How many bubble keys are retained; the map must track the stream.
  @visibleForTesting
  int get debugBubbleKeyCount => _bubbleKeys.length;

  /// Opens the note a reply quotes.
  ///
  /// When the parent bubble is on screen this scrolls to it and flashes it;
  /// when the list has let it go (deleted from the viewport, not the stream)
  /// a small sheet shows the original instead of doing nothing.
  Future<void> _openParent(ChatNote parent) async {
    final target = _bubbleKeys[parent.uuid]?.currentContext;
    if (target == null) {
      await _showParentPreview(parent);
      return;
    }
    Scrollable.ensureVisible(
      target,
      alignment: 0.5,
      duration: _reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
    );
    _flashBubble(parent.uuid);
  }

  /// Shows the quoted parent's body when its bubble is not in the list.
  Future<void> _showParentPreview(ChatNote parent) {
    final theme = M3ETheme.of(context);
    return M3EBottomSheet.show<void>(
      context,
      initialValue: M3EBottomSheetValue.expanded,
      builder: (sheetContext) => Material(
        type: MaterialType.transparency,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 24),
            child: Text(
              parent.body,
              key: const ValueKey('chat-quote-fallback'),
              style: theme.typography.baseline.bodyMedium.copyWith(
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _flashBubble(String uuid) {
    _highlightTimer?.cancel();
    setState(() => _highlightedUuid = uuid);
    _highlightTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _highlightedUuid = null);
    });
  }

  /// Flattened list rows: a heading row (note == null) or a note row.
  List<(ChatDayGroup, ChatNote?)> _rowsOf(ChatViewModel vm) => [
    for (final group in vm.groups) ...[
      (group, null),
      for (final note in group.notes) (group, note),
    ],
  ];

  /// Grows the mounted history when the list reaches its oldest loaded note.
  /// The stream is newest-first while the list is oldest-first, so older notes
  /// are above: a position near zero asks for the next page. The loaded-count
  /// guard stops repeated scroll notifications from stacking pages.
  void _maybeLoadOlder() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels > 120) return;
    final loaded = ref.read(chatHistoryNotesProvider).value?.length ?? 0;
    if (loaded < ref.read(chatHistorySizeProvider)) return;
    _loadAnchor = _scroll.position.maxScrollExtent;
    ref.read(chatHistorySizeProvider.notifier).loadOlder();
  }

  String _dayLabel(ChatDayGroup group, AppLocalizations l10n, DateTime now) {
    return chatDayLabel(
      dateKey: group.dateKey,
      now: now,
      l10n: l10n,
      locale: Localizations.localeOf(context).toLanguageTag(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final vm = ref.watch(chatViewModelProvider);
    final canRecordVoice = ref.watch(voiceMemoAvailableProvider);
    final now = ref.watch(nowProvider);
    final rows = _rowsOf(vm);
    final byUuid = {
      for (final group in vm.groups)
        for (final note in group.notes) note.uuid: note,
    };
    // Keys outlive the widgets they name: drop entries for notes that left
    // the stream so the map stays in step with what is on screen.
    _bubbleKeys.removeWhere((uuid, _) => !byUuid.containsKey(uuid));

    // The stream arrives asynchronously: keep the newest note in view the
    // first time data lands, without fighting the user afterwards.
    ref.listen(chatHistoryNotesProvider, (previous, next) {
      if (next.hasValue && !_didInitialScroll) {
        _didInitialScroll = true;
        _scheduleScrollToBottom();
        return;
      }
      // Older notes were prepended above the viewport: keep the reader on the
      // note they were looking at instead of letting the content jump.
      final anchor = _loadAnchor;
      final grew = (next.value?.length ?? 0) > (previous?.value?.length ?? 0);
      if (anchor == null || !grew) return;
      _loadAnchor = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        final delta = _scroll.position.maxScrollExtent - anchor;
        if (delta > 0) _scroll.jumpTo(_scroll.offset + delta);
      });
    });

    return Scaffold(
      // The shell paints the shared ambient backdrop behind the branch.
      backgroundColor: Colors.transparent,
      appBar: M3EAppBar.top(
        backgroundColor: Colors.transparent,
        titleText: l10n.chatTitle,
        actions: const [SearchAction(), SettingsAction()],
      ),
      body: Column(
        children: [
          Expanded(
            child: vm.groups.isEmpty
                ? ChatEmptyState(onWrite: _focus.requestFocus)
                : Center(
                    child: AppWindowBuilder(
                      builder: (context, constraints, size) => ConstrainedBox(
                        // My design decision: no second pane for a single
                        // stream. M3's messaging list-detail example is for
                        // many threads.
                        constraints: BoxConstraints(
                          maxWidth: size.isWide ? 640 : double.infinity,
                        ),
                        child: ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                          itemCount: rows.length,
                          itemBuilder: (context, index) {
                            final (group, note) = rows[index];
                            if (note == null) {
                              return ChatDateHeading(
                                label: _dayLabel(group, l10n, now),
                              );
                            }
                            return SpringEntrance(
                              key: ValueKey('chat-note-${note.id}'),
                              // M3 publishes no stagger values: notes appear
                              // together rather than in a choreographed cascade.
                              staggerStep: Duration.zero,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: NoteCard(
                                  key: _bubbleKey(note.uuid),
                                  note: note,
                                  parent: note.parentUuid == null
                                      ? null
                                      : byUuid[note.parentUuid],
                                  highlighted: _highlightedUuid == note.uuid,
                                  onTapParent: byUuid[note.parentUuid] == null
                                      ? null
                                      : () => _openParent(
                                          byUuid[note.parentUuid]!,
                                        ),
                                  onLongPress: () => _showNoteActions(note),
                                  onReply: () =>
                                      setState(() => _replyTo = note),
                                  onOpenLink: _openLink,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
          ),
          if (_recording)
            VoiceRecorderBar(
              transcript: _partialTranscript,
              onStop: _stopRecording,
              onCancel: _cancelRecording,
            )
          else if (_draft case final draft?)
            _VoiceDraftCard(
              draft: draft,
              onSend: _sendDraft,
              onDiscard: _discardDraft,
            ),
          ChatComposer(
            controller: _controller,
            focusNode: _focus,
            hasText: _hasText,
            onSend: _send,
            canRecordVoice: canRecordVoice,
            // Recording owns the mic; a pending voice draft is asked about
            // rather than silently blocking a new recording.
            onMicTap: _recording || _startingRecording ? null : _onMicTap,
            replyingTo: _replyTo,
            onCancelReply: () => setState(() => _replyTo = null),
          ),
        ],
      ),
    );
  }
}

/// A stopped recording waiting for Send or Discard.
class _VoiceDraft {
  const _VoiceDraft({required this.path, required this.transcript});

  final String path;
  final String transcript;
}

/// Draft card above the composer: listen, read the transcript, then send or
/// throw it away. Discarding deletes the audio file.
class _VoiceDraftCard extends StatelessWidget {
  const _VoiceDraftCard({
    required this.draft,
    required this.onSend,
    required this.onDiscard,
  });

  final _VoiceDraft draft;
  final VoidCallback onSend;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);

    return Container(
      key: const ValueKey('chat-draft'),
      color: theme.colorScheme.surfaceContainer,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: M3ECard(
            variant: M3ECardVariant.filled,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                VoiceMemoPlayer(path: draft.path),
                if (draft.transcript.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    l10n.voiceTranscript,
                    style: theme.typography.baseline.labelSmall.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    draft.transcript,
                    key: const ValueKey('chat-draft-transcript'),
                    // Bounded: a long memo at 2x text must not push the
                    // actions or the note list off-screen.
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.baseline.bodySmall.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ],
                // Wrap, not Row: the two labels must survive 2x text on a
                // narrow phone without overflowing.
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      M3EButton(
                        key: const ValueKey('chat-draft-discard'),
                        style: M3EButtonStyle.text,
                        onPressed: onDiscard,
                        label: Text(l10n.voiceDiscard),
                      ),
                      M3EButton(
                        key: const ValueKey('chat-draft-send'),
                        onPressed: onSend,
                        label: Text(l10n.voiceSend),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
