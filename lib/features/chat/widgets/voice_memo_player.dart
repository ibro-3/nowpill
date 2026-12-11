import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import '../../../core/widgets/app_icon_button.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../voice/voice_playback.dart';

/// Whether [path] exists on this device.
///
/// Web has no file system: a memo synced there keeps only its transcript.
/// A path that cannot be read counts as missing rather than throwing.
bool voiceFileExists(String path) {
  if (kIsWeb) return false;
  try {
    return File(path).existsSync();
  } catch (_) {
    return false;
  }
}

/// Play/pause control, duration and a thin progress bar for one voice memo.
///
/// Every player shares one [VoicePlaybackController], so starting a memo
/// stops whichever memo was playing. When the audio file is gone (restored on
/// another device, or cleaned up) the control is disabled instead of throwing.
class VoiceMemoPlayer extends ConsumerWidget {
  const VoiceMemoPlayer({required this.path, super.key});

  /// Device-local audio file for the memo.
  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final controller = ref.watch(voicePlaybackProvider);
    final available = voiceFileExists(path);

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final active = controller.playingPath == path;
        return StreamBuilder<bool>(
          stream: controller.playingStream,
          builder: (context, playingSnapshot) {
            final playing = active && (playingSnapshot.data ?? false);
            return Row(
              children: [
                AppIconButton(
                  key: ValueKey('voice-play-$path'),
                  variant: M3EIconButtonVariant.filled,
                  icon: Icon(playing ? M3EIcons.pause : M3EIcons.play_arrow),
                  tooltip: !available
                      ? l10n.voiceUnavailable
                      : playing
                      ? l10n.voicePause
                      : l10n.voicePlay,
                  onPressed: available ? () => controller.toggle(path) : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: StreamBuilder<Duration?>(
                    stream: controller.durationStream,
                    builder: (context, durationSnapshot) {
                      final duration = active ? durationSnapshot.data : null;
                      return StreamBuilder<Duration>(
                        stream: controller.positionStream,
                        builder: (context, positionSnapshot) {
                          final position = active
                              ? positionSnapshot.data ?? Duration.zero
                              : Duration.zero;
                          final total = duration ?? Duration.zero;
                          final progress = total.inMilliseconds == 0
                              ? 0.0
                              : (position.inMilliseconds /
                                        total.inMilliseconds)
                                    .clamp(0.0, 1.0);
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              M3EProgressIndicator.linear(
                                value: progress,
                                linearSize: M3EProgressIndicatorSize.s,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _formatDuration(total),
                                style: theme.typography.baseline.labelSmall
                                    .copyWith(
                                      color: theme
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                              ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

String _formatDuration(Duration duration) {
  final minutes = duration.inMinutes;
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}
