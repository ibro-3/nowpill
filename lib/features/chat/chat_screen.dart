import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/app_format.dart';
import '../../core/layout/window_size_builder.dart';
import '../../core/motion/motion_scheme_provider.dart';
import '../../core/motion/spring_entrance.dart';
import '../../core/platform/link_launcher.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/providers.dart';
import '../../domain/chat_links.dart';
import '../../domain/date_utils.dart';
import '../../l10n/generated/app_localizations.dart';
import '../shell/feature_placeholders.dart';
import '../undo/undo_snackbar.dart';
import 'chat_providers.dart';
import 'chat_view_model.dart';
import 'widgets/chat_composer.dart';
import 'widgets/chat_date_heading.dart';
import 'widgets/chat_empty_state.dart';
import 'widgets/note_card.dart';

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

  @override
  void initState() {
    super.initState();
    // The M3E clear affordance empties the controller directly, so track text
    // through the listener rather than relying only on onChanged callbacks.
    _controller.addListener(() {
      final hasText = _controller.text.trim().isNotEmpty;
      if (hasText != _hasText && mounted) setState(() => _hasText = hasText);
    });
    _didInitialScroll = ref.read(allChatNotesProvider).hasValue;
    _scheduleScrollToBottom(animate: false);
    if (widget.autoFocusCompose) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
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
      title: note.body,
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
    if (!mounted) return;
    if (_replyTo?.uuid == note.uuid) setState(() => _replyTo = null);
    showDeleteUndo(context, ref, snapshot);
  }

  GlobalKey _bubbleKey(String uuid) =>
      _bubbleKeys.putIfAbsent(uuid, GlobalKey.new);

  /// Jumps to the parent bubble and flashes it so the eye can land on it.
  void _jumpToParent(ChatNote child) {
    final parentUuid = child.parentUuid;
    if (parentUuid == null) return;
    final target = _bubbleKeys[parentUuid]?.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      alignment: 0.5,
      duration: _reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
    );
    _flashBubble(parentUuid);
  }

  void _flashBubble(String uuid) {
    _highlightTimer?.cancel();
    setState(() => _highlightedUuid = uuid);
    _highlightTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _highlightedUuid = null);
    });
  }

  String _dayLabel(ChatDayGroup group, AppLocalizations l10n) {
    final today = formatDate(DateTime.now());
    final yesterday = formatDate(
      DateTime.now().subtract(const Duration(days: 1)),
    );
    if (group.dateKey == today) return l10n.chatToday;
    if (group.dateKey == yesterday) return l10n.chatYesterday;
    final date = parseDate(group.dateKey);
    final locale = Localizations.localeOf(context).toLanguageTag();
    return AppFormat.fullDate(date, locale);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final vm = ref.watch(chatViewModelProvider);
    final byUuid = {
      for (final group in vm.groups)
        for (final note in group.notes) note.uuid: note,
    };

    // The stream arrives asynchronously: keep the newest note in view the
    // first time data lands, without fighting the user afterwards.
    ref.listen(allChatNotesProvider, (previous, next) {
      if (next.hasValue && !_didInitialScroll) {
        _didInitialScroll = true;
        _scheduleScrollToBottom();
      }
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
                        child: ListView(
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                          children: [
                            for (final group in vm.groups) ...[
                              ChatDateHeading(label: _dayLabel(group, l10n)),
                              for (final note in group.notes)
                                SpringEntrance(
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
                                      highlighted:
                                          _highlightedUuid == note.uuid,
                                      onTapParent:
                                          byUuid[note.parentUuid] == null
                                          ? null
                                          : () => _jumpToParent(note),
                                      onLongPress: () => _showNoteActions(note),
                                      onReply: () =>
                                          setState(() => _replyTo = note),
                                      onOpenLink: _openLink,
                                    ),
                                  ),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
          ChatComposer(
            controller: _controller,
            focusNode: _focus,
            hasText: _hasText,
            onSend: _send,
            replyingTo: _replyTo,
            onCancelReply: () => setState(() => _replyTo = null),
          ),
        ],
      ),
    );
  }
}
