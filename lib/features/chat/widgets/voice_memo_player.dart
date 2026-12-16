import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import '../../../core/widgets/app_icon_button.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../voice/voice_playback.dart';

/// Whether [path] exists on this device.
///
/// A path that cannot be read counts as missing rather than throwing.
bool voiceFileExists(String path) {
  try {
    return File(path).existsSync();
  } catch (_) {
    return false;
  }
}

/// Play/pause control, duration and a tappable progress bar for one voice memo.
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
    if (available && controller.knownDuration(path) == null) {
      // Cached after the first load; a no-op while another memo plays.
      controller.probeDuration(path);
    }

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
                      final duration = active
                          ? durationSnapshot.data ??
                                controller.knownDuration(path)
                          : controller.knownDuration(path);
                      return StreamBuilder<Duration>(
                        stream: controller.positionStream,
                        builder: (context, positionSnapshot) {
                          final position = active
                              ? positionSnapshot.data ?? Duration.zero
                              : Duration.zero;
                          final total = duration;
                          final progress =
                              total == null || total.inMilliseconds == 0
                              ? 0.0
                              : (position.inMilliseconds / total.inMilliseconds)
                                    .clamp(0.0, 1.0);
                          return LayoutBuilder(
                            builder: (context, constraints) {
                              final step = total == null
                                  ? null
                                  : Duration(
                                      milliseconds: (total.inMilliseconds * 0.1)
                                          .round(),
                                    );
                              final forward = step == null
                                  ? null
                                  : position + step;
                              final back = step == null
                                  ? null
                                  : position - step;
                              return Semantics(
                                // The waveform is a slider: expose value and
                                // increase/decrease so it is seekable without
                                // touch. A 10% step keeps it usable when the
                                // exact duration is unknown.
                                slider: total != null,
                                value:
                                    '${_formatDuration(position)} / '
                                    '${total == null ? _unknownDuration : _formatDuration(total)}',
                                increasedValue: forward == null
                                    ? null
                                    : _formatDuration(forward),
                                decreasedValue: back == null
                                    ? null
                                    : _formatDuration(
                                        back < Duration.zero
                                            ? Duration.zero
                                            : back,
                                      ),
                                onIncrease: total == null
                                    ? null
                                    : () => controller.seek(
                                        path,
                                        (progress + 0.1).clamp(0.0, 1.0),
                                      ),
                                onDecrease: total == null
                                    ? null
                                    : () => controller.seek(
                                        path,
                                        (progress - 0.1).clamp(0.0, 1.0),
                                      ),
                                child: GestureDetector(
                                  key: ValueKey('voice-seek-$path'),
                                  behavior: HitTestBehavior.opaque,
                                  onTapDown: (details) {
                                    final width = constraints.maxWidth;
                                    if (width <= 0) return;
                                    controller.seek(
                                      path,
                                      (details.localPosition.dx / width).clamp(
                                        0.0,
                                        1.0,
                                      ),
                                    );
                                  },
                                  // Bar and label share one 48dp hit target so
                                  // seeking stays comfortably tappable.
                                  child: SizedBox(
                                    height: 48,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        M3EProgressIndicator.linear(
                                          value: progress,
                                          linearSize:
                                              M3EProgressIndicatorSize.s,
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          total == null
                                              ? _unknownDuration
                                              : _formatDuration(total),
                                          style: theme
                                              .typography
                                              .baseline
                                              .labelSmall
                                              .copyWith(
                                                color: theme
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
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

/// Shown until a memo's duration is known, so it never reads a false 0:00.
const _unknownDuration = '--:--';

String _formatDuration(Duration duration) {
  final minutes = duration.inMinutes;
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}
