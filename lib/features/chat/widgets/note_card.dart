import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import '../../../core/format/app_format.dart';
import '../../../core/theme/app_surfaces.dart';
import '../../../data/db/app_database.dart';
import '../../../domain/chat_links.dart';
import '../../../l10n/generated/app_localizations.dart';
import 'voice_memo_player.dart';

/// A single note in the thought stream, drawn as one of my chat bubbles.
///
/// From M3: a filled card uses `surface container highest` with 12dp corners,
/// 16dp horizontal padding and `on surface` body text. Links use `primary` and
/// are underlined (links are `primary` in M3; TYPO §Accessibility). Every note
/// is mine, so bubbles hug the trailing edge and the small corner sits on that
/// side; the 82% width cap keeps a long note from spanning the whole pane.
class NoteCard extends StatelessWidget {
  const NoteCard({
    required this.note,
    required this.onLongPress,
    required this.onReply,
    required this.onOpenLink,
    this.parent,
    this.onTapParent,
    this.highlighted = false,
    super.key,
  });

  final ChatNote note;

  /// The note this one replies to, when it is still in the loaded stream.
  ///
  /// Null (deleted or not loaded) hides the quote entirely.
  final ChatNote? parent;

  /// Opens the long-press action sheet.
  final VoidCallback onLongPress;

  /// Starts a reply to this note (also triggered by swiping it end-ward).
  final VoidCallback onReply;

  /// Scrolls to [parent]. Null when the parent is gone or not loaded.
  final VoidCallback? onTapParent;

  /// Briefly outlines the bubble after a quote jumps to it.
  final bool highlighted;

  final ValueChanged<String> onOpenLink;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final time = AppFormat.time(note.createdAt.toLocal(), locale);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final transcript = note.transcript?.trim() ?? '';
    final audioPath = note.audioPath;
    // Audio is device-local: a note restored from another device keeps its
    // transcript but has no file to play.
    final hasAudio = audioPath != null && voiceFileExists(audioPath);
    final radius = BorderRadius.only(
      topLeft: const Radius.circular(AppShape.section),
      topRight: const Radius.circular(AppShape.section),
      bottomLeft: Radius.circular(rtl ? AppShape.xsmall : AppShape.section),
      bottomRight: Radius.circular(rtl ? AppShape.section : AppShape.xsmall),
    );

    return LayoutBuilder(
      builder: (context, constraints) => Align(
        alignment: AlignmentDirectional.centerEnd,
        child: ConstrainedBox(
          // 82% of the pane, not the window: the stream is capped at 640dp on
          // wide layouts but the bubble should still leave a gutter.
          constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.82),
          // Swiping end-ward replies and springs back: confirmDismiss always
          // returns false, so the bubble never leaves the stream. endToStart
          // mirrors in RTL, so the gesture is "toward the start" everywhere.
          child: Dismissible(
            key: ValueKey('reply-swipe-${note.uuid}'),
            direction: DismissDirection.endToStart,
            confirmDismiss: (_) async {
              onReply();
              return false;
            },
            background: Container(
              alignment: AlignmentDirectional.centerEnd,
              padding: const EdgeInsetsDirectional.only(end: 20),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: radius,
              ),
              child: Icon(
                M3EIcons.reply,
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
            child: M3ECard(
              variant: M3ECardVariant.filled,
              borderRadius: radius,
              border: highlighted
                  ? BorderSide(color: theme.colorScheme.primary, width: 2)
                  : null,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              onLongPress: onLongPress,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (parent != null)
                    _QuoteBlock(
                      childUuid: note.uuid,
                      parent: parent!,
                      onTapParent: onTapParent,
                    ),
                  if (hasAudio) ...[
                    VoiceMemoPlayer(path: audioPath),
                    const SizedBox(height: 8),
                  ],
                  // A saved memo stores its transcript as the body too (so
                  // text search finds it); show it once, as the subtext.
                  if (note.body.isNotEmpty && note.body != transcript) ...[
                    _LinkedBody(
                      key: ValueKey('body-${note.uuid}'),
                      body: note.body,
                      onOpenLink: onOpenLink,
                      l10n: AppLocalizations.of(context),
                    ),
                    const SizedBox(height: 6),
                  ],
                  if (transcript.isNotEmpty) ...[
                    Text(
                      transcript,
                      key: ValueKey('voice-transcript-${note.uuid}'),
                      style: theme.typography.baseline.bodySmall.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                  Semantics(
                    label: time,
                    child: Text(
                      time,
                      style: theme.typography.baseline.labelSmall.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The quoted parent above a reply body.
///
/// A tinted, recessed block: two lines of the parent, ellipsized, tappable to
/// jump back to the original. It is only built when the parent is loaded, so a
/// reply to a deleted note renders as a plain bubble.
class _QuoteBlock extends StatelessWidget {
  const _QuoteBlock({
    required this.childUuid,
    required this.parent,
    this.onTapParent,
  });

  final String childUuid;
  final ChatNote parent;
  final VoidCallback? onTapParent;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: onTapParent != null,
        // Only name the action when the quote can actually open something;
        // an inert quote should not promise a tap that does nothing.
        label: onTapParent == null ? null : l10n.chatOpenOriginal,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTapParent,
          child: Container(
            key: ValueKey('chat-quote-$childUuid'),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(AppShape.small),
            ),
            child: Text(
              parent.body,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.baseline.bodySmall.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Renders a body as rich text, turning detected URLs into tappable spans.
class _LinkedBody extends StatefulWidget {
  const _LinkedBody({
    required this.body,
    required this.onOpenLink,
    required this.l10n,
    super.key,
  });

  final String body;
  final ValueChanged<String> onOpenLink;
  final AppLocalizations l10n;

  @override
  State<_LinkedBody> createState() => _LinkedBodyState();
}

class _LinkedBodyState extends State<_LinkedBody> {
  final _recognizers = <TapGestureRecognizer>[];

  void _releaseRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  @override
  void didUpdateWidget(covariant _LinkedBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.body != widget.body) _releaseRecognizers();
  }

  @override
  void dispose() {
    _releaseRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Rebuilt spans own fresh recognizers; the previous ones are no longer in
    // the tree, so release them here as well as on body changes/dispose.
    _releaseRecognizers();

    final theme = M3ETheme.of(context);
    final bodyStyle = theme.typography.baseline.bodyMedium.copyWith(
      color: theme.colorScheme.onSurface,
    );
    // From M3: links are primary and underlined. Baseline body text is never
    // emphasized; emphasis is reserved for actions/selection.
    final linkStyle = bodyStyle.copyWith(
      color: theme.colorScheme.primary,
      decoration: TextDecoration.underline,
    );

    final children = <InlineSpan>[];
    for (final segment in parseChatBody(widget.body)) {
      if (!segment.isLink) {
        children.add(TextSpan(text: segment.text));
        continue;
      }
      final recognizer = TapGestureRecognizer()
        ..onTap = () => widget.onOpenLink(segment.text);
      _recognizers.add(recognizer);
      children.add(
        TextSpan(
          text: segment.text,
          style: linkStyle,
          recognizer: recognizer,
          semanticsLabel: widget.l10n.chatLinkSemantic(segment.text),
        ),
      );
    }
    return Text.rich(
      TextSpan(style: bodyStyle, children: children),
      textAlign: TextAlign.start,
    );
  }
}
