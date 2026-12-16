import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import '../../../core/theme/app_surfaces.dart';
import '../../../core/widgets/app_icon_button.dart';
import '../../../data/db/app_database.dart';
import '../../../data/repositories/chat_repository.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Docked composer for sending a note to yourself.
///
/// From M3: a filled text field is 56dp tall with 8dp top/bottom padding and a
/// clear affordance once text is present; the filled icon button is the single
/// high-emphasis action, and Enter sends. Docking above navigation and the
/// 8dp gap to Send are my design decisions (M3 has no chat composer spec).
/// While replying, a strip above the field names the parent and can be
/// cancelled without losing the draft.
class ChatComposer extends StatelessWidget {
  const ChatComposer({
    required this.controller,
    required this.focusNode,
    required this.hasText,
    required this.onSend,
    this.canRecordVoice = false,
    this.onMicTap,
    this.replyingTo,
    this.onCancelReply,
    this.onChanged,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool hasText;
  final VoidCallback onSend;

  /// Whether the microphone button is offered (Android and iOS only).
  final bool canRecordVoice;

  /// Starts a voice memo; null disables the mic while one is recording.
  final VoidCallback? onMicTap;

  /// The note being answered; null hides the reply strip.
  final ChatNote? replyingTo;

  /// Clears [replyingTo] without touching the draft.
  final VoidCallback? onCancelReply;

  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;

    return Container(
      color: theme.colorScheme.surfaceContainer,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      // Match the 640dp note stream so the composer doesn't detach from it on
      // wide windows, while the surface still spans the full pane width.
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (replyingTo != null)
                _ReplyStrip(
                  note: replyingTo!,
                  onCancel: onCancelReply,
                  l10n: l10n,
                  theme: theme,
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: M3ETextField(
                      controller: controller,
                      focusNode: focusNode,
                      label: l10n.chatComposerLabel,
                      maxLines: 4,
                      minLines: 1,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => onSend(),
                      onChanged: onChanged,
                      showClearButton: true,
                      clearButtonSemanticsLabel: l10n.chatClear,
                      maxLength: kMaxChatNoteLength,
                      showCounter: false,
                    ),
                  ),
                  if (canRecordVoice) ...[
                    const SizedBox(width: 8),
                    Padding(
                      // Align the 48dp target with the first line of the field.
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AppIconButton(
                        key: const ValueKey('chat-mic'),
                        size: M3EIconButtonSize.sm,
                        icon: const Icon(M3EIcons.mic),
                        tooltip: l10n.voiceRecord,
                        onPressed: onMicTap,
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  Padding(
                    // Align the 48dp target with the first line of the field.
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AppIconButton(
                      variant: M3EIconButtonVariant.filled,
                      size: M3EIconButtonSize.sm,
                      icon: rtl
                          ? Transform.rotate(
                              angle: math.pi,
                              child: const Icon(M3EIcons.send),
                            )
                          : const Icon(M3EIcons.send),
                      tooltip: l10n.chatSend,
                      semanticLabel: l10n.chatSend,
                      onPressed: hasText ? onSend : null,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Names the note being answered and offers a way out of the reply.
class _ReplyStrip extends StatelessWidget {
  const _ReplyStrip({
    required this.note,
    required this.onCancel,
    required this.l10n,
    required this.theme,
  });

  final ChatNote note;
  final VoidCallback? onCancel;
  final AppLocalizations l10n;
  final M3EThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppShape.card),
      ),
      child: Row(
        children: [
          Icon(
            M3EIcons.reply,
            size: 18,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.chatReplyingTo,
                  style: theme.typography.baseline.labelSmall.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  note.body,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.baseline.bodySmall.copyWith(
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
          AppIconButton(
            key: const ValueKey('chat-cancel-reply'),
            icon: const Icon(M3EIcons.close),
            tooltip: l10n.chatCancelReply,
            semanticLabel: l10n.chatCancelReply,
            onPressed: onCancel,
          ),
        ],
      ),
    );
  }
}
