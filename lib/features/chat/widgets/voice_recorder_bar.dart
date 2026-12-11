import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import '../../../core/widgets/app_icon_button.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Live recording strip above the composer: partial transcript plus Stop and
/// Cancel. Cancelling throws the recording away; Stop turns it into a draft.
class VoiceRecorderBar extends StatelessWidget {
  const VoiceRecorderBar({
    required this.transcript,
    required this.onStop,
    required this.onCancel,
    super.key,
  });

  /// Best-effort partial speech-to-text; empty until words arrive.
  final String transcript;

  final VoidCallback onStop;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);

    return Container(
      color: theme.colorScheme.surfaceContainer,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Row(
            children: [
              Semantics(
                label: l10n.voiceRecord,
                child: Icon(M3EIcons.mic, color: theme.colorScheme.error),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  transcript,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.baseline.bodyMedium.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              AppIconButton(
                key: const ValueKey('chat-record-cancel'),
                icon: const Icon(M3EIcons.close),
                tooltip: l10n.voiceCancel,
                onPressed: onCancel,
              ),
              AppIconButton(
                key: const ValueKey('chat-record-stop'),
                variant: M3EIconButtonVariant.filled,
                icon: const Icon(M3EIcons.stop),
                tooltip: l10n.voiceStop,
                onPressed: onStop,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
