import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/motion/spring_switcher.dart';
import '../../../core/platform/haptics.dart';
import '../../../core/widgets/app_icon_button.dart';
import '../../../core/widgets/connected_choice_group.dart';
import '../../../core/widgets/spring_progress.dart';
import '../../../domain/habit_timer.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Collapsible focus timer for the Runner step: countdown, stopwatch, or
/// Pomodoro, driven by a [Ticker] and the pure [HabitTimerSession].
///
/// The clock is time-driven (like the ambient backdrop), not spring-driven;
/// the ring itself springs to each new value via [SpringWavyProgressBar] and
/// goes flat under reduced motion.
class HabitTimerCard extends ConsumerStatefulWidget {
  const HabitTimerCard({super.key});

  @override
  ConsumerState<HabitTimerCard> createState() => _HabitTimerCardState();
}

class _HabitTimerCardState extends ConsumerState<HabitTimerCard>
    with SingleTickerProviderStateMixin {
  final HabitTimerSession _session = HabitTimerSession();
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final delta = elapsed - _lastTick;
    _lastTick = elapsed;
    if (delta <= Duration.zero) return;
    final beforePhase = _session.phase;
    final beforePomodoros = _session.completedPomodoros;
    final wasFinished = _session.isFinished;
    setState(() => _session.tick(delta));
    if (_session.mode == TimerMode.pomodoro &&
        _session.completedPomodoros > beforePomodoros &&
        beforePhase == PomodoroPhase.focus) {
      ref.read(hapticsProvider).medium();
    }
    if (!wasFinished && _session.isFinished) {
      ref.read(hapticsProvider).light();
    }
    if (!_session.running) {
      _ticker.stop();
      _lastTick = Duration.zero;
    }
  }

  void _toggleRunning() {
    setState(() {
      if (_session.running) {
        _session.pause();
        _ticker.stop();
      } else {
        _session.start();
        _lastTick = Duration.zero;
        _ticker.start();
      }
    });
  }

  void _reset() {
    setState(() {
      _session.reset();
      _ticker.stop();
      _lastTick = Duration.zero;
    });
  }

  void _setMode(TimerMode mode) {
    setState(() {
      _session
        ..pause()
        ..setMode(mode);
      _ticker.stop();
      _lastTick = Duration.zero;
    });
  }

  void _shiftTarget(int minutesDelta) {
    final next = _session.countdownTarget + Duration(minutes: minutesDelta);
    setState(() => _session.setCountdownTarget(next));
  }

  /// Time shown in the ring center for the current mode and phase.
  Duration get _display {
    switch (_session.mode) {
      case TimerMode.countdown:
        return _session.remaining ?? Duration.zero;
      case TimerMode.stopwatch:
        return _session.elapsed;
      case TimerMode.pomodoro:
        final position =
            _session.elapsed.inMicroseconds %
            HabitTimerSession.pomodoroCycle.inMicroseconds;
        final focus = _session.phase == PomodoroPhase.focus;
        final length = focus
            ? HabitTimerSession.focusLength
            : HabitTimerSession.restLength;
        final inPhase = focus
            ? position
            : position - HabitTimerSession.focusLength.inMicroseconds;
        return length - Duration(microseconds: inPhase);
    }
  }

  String _format(Duration d) {
    final hours = d.inHours;
    final minutes = (d.inMinutes % 60).toString().padLeft(2, '0');
    final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final scheme = theme.colorScheme;
    final isPomodoro = _session.mode == TimerMode.pomodoro;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        M3EButton.icon(
          onPressed: () => setState(() => _expanded = !_expanded),
          style: M3EButtonStyle.tonal,
          icon: const Icon(M3EIcons.timer, size: 18),
          label: Text(l10n.timerTitle),
        ),
        SpringSwitcher(
          switchKey: _expanded,
          child: !_expanded
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: M3ECard(
                    variant: M3ECardVariant.filled,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        ConnectedChoiceGroup<TimerMode>(
                          values: TimerMode.values,
                          labels: [
                            l10n.timerCountdown,
                            l10n.timerStopwatch,
                            l10n.timerPomodoro,
                          ],
                          selected: _session.mode,
                          onChanged: _setMode,
                        ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: 96,
                              height: 96,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  SpringWavyProgressBar(
                                    circular: true,
                                    value: _session.progress,
                                    color: scheme.primary,
                                    semanticsLabel: l10n.timerTitle,
                                    semanticsValue: _format(_display),
                                  ),
                                  Text(
                                    _format(_display),
                                    style: theme
                                        .typography
                                        .emphasized
                                        .titleMedium
                                        .copyWith(
                                          color: scheme.onSurface,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 16),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (isPomodoro)
                                  Text(
                                    _session.phase == PomodoroPhase.focus
                                        ? l10n.timerFocus
                                        : l10n.timerBreak,
                                    style: theme
                                        .typography
                                        .emphasized
                                        .titleSmall
                                        .copyWith(color: scheme.primary),
                                  ),
                                if (isPomodoro)
                                  Text(
                                    l10n.pomodoroCount(
                                      _session.completedPomodoros,
                                    ),
                                    style: theme.typography.baseline.labelSmall
                                        .copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                  ),
                                if (_session.mode == TimerMode.countdown)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _stepper(
                                        icon: M3EIcons.remove,
                                        tooltip: l10n.decrease,
                                        onTap:
                                            _session.countdownTarget >
                                                const Duration(minutes: 5)
                                            ? () => _shiftTarget(-5)
                                            : null,
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                        ),
                                        child: Text(
                                          '${_session.countdownTarget.inMinutes} min',
                                          style: theme
                                              .typography
                                              .baseline
                                              .labelMedium,
                                        ),
                                      ),
                                      _stepper(
                                        icon: M3EIcons.add,
                                        tooltip: l10n.increase,
                                        onTap:
                                            _session.countdownTarget <
                                                const Duration(minutes: 60)
                                            ? () => _shiftTarget(5)
                                            : null,
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AppIconButton(
                              variant: M3EIconButtonVariant.filled,
                              icon: Icon(
                                _session.running
                                    ? M3EIcons.pause
                                    : M3EIcons.play_arrow,
                              ),
                              tooltip: _session.running
                                  ? l10n.timerPause
                                  : l10n.timerStart,
                              onPressed: _toggleRunning,
                            ),
                            const SizedBox(width: 8),
                            AppIconButton(
                              variant: M3EIconButtonVariant.standard,
                              icon: const Icon(M3EIcons.replay),
                              tooltip: l10n.timerReset,
                              onPressed: _reset,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _stepper({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onTap,
  }) {
    return Semantics(
      button: true,
      label: tooltip,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Icon(
              icon,
              size: 20,
              color: onTap == null
                  ? M3ETheme.of(context).colorScheme.outlineVariant
                  : M3ETheme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
