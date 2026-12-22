import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/app_icon_button.dart';
import '../../../core/widgets/spring_progress.dart';
import '../../../data/db/app_database.dart';
import '../../../domain/enums.dart';
import '../../../domain/habit_timer_state.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../habit_timer_providers.dart';

/// Opens the focus-timer sheet for [habit].
///
/// [clock] is the test seam: the sheet's ticker reads it instead of
/// [DateTime.now] so widget tests can drive the countdown deterministically.
Future<void> showHabitTimerSheet(
  BuildContext context, {
  required Habit habit,
  DateTime Function()? clock,
}) {
  final l10n = AppLocalizations.of(context);
  return M3EBottomSheet.showAdaptive<void>(
    context,
    title: l10n.timerTitle,
    initialValue: M3EBottomSheetValue.expanded,
    builder: (_) => HabitTimerSheet(habit: habit, clock: clock),
  );
}

/// The entry point for a timed goal: a 48dp icon button that opens
/// [HabitTimerSheet].
///
/// Renders nothing unless [appliesTo] holds, so timed-goal habits are the only
/// ones that ever show it (the invariant is UI-enforced, the engine guards it
/// again).
class HabitTimerButton extends ConsumerWidget {
  const HabitTimerButton({required this.habit, this.clock, super.key});

  final Habit habit;
  final DateTime Function()? clock;

  /// A build habit whose daily goal is a duration is the only one that can
  /// run the timer.
  static bool appliesTo(Habit habit) =>
      habit.timed &&
      habit.targetAmount != null &&
      habit.kind == HabitKind.build;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!appliesTo(habit)) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final running = ref.watch(
      habitTimerProvider.select(
        (sessions) => sessions[habit.id]?.running ?? false,
      ),
    );
    return AppIconButton(
      key: ValueKey('habit-timer-${habit.id}'),
      variant: running
          ? M3EIconButtonVariant.filled
          : M3EIconButtonVariant.standard,
      icon: Icon(running ? M3EIcons.timer : M3EIcons.timer_outlined),
      tooltip: l10n.timerTitle,
      onPressed: () => showHabitTimerSheet(context, habit: habit, clock: clock),
    );
  }
}

/// Focus timer for one timed habit: a spring ring, the remaining time, and
/// pause/resume/finish over the persisted session in [habitTimerProvider].
///
/// The one-second ticker is the only path that auto-finishes at the target
/// while the app is alive: reaching it logs the check-in through
/// `finish(logCheckin: true)` exactly once and closes the sheet. Finishing
/// before the target asks first; dismissing that question leaves the session
/// running.
class HabitTimerSheet extends ConsumerStatefulWidget {
  const HabitTimerSheet({required this.habit, this.clock, super.key});

  final Habit habit;
  final DateTime Function()? clock;

  @override
  ConsumerState<HabitTimerSheet> createState() => _HabitTimerSheetState();
}

class _HabitTimerSheetState extends ConsumerState<HabitTimerSheet> {
  late final Timer _ticker;
  late DateTime _now;
  bool _busy = false;

  /// True while the early-finish question is open: the ticker must not finish
  /// underneath it (popping the dialog instead of the sheet would wedge
  /// [_busy] with the sheet still open).
  bool _confirming = false;

  DateTime get _clockNow => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _now = _clockNow;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    // A session already at its target when the sheet opens finishes on the
    // first frame instead of waiting a second.
    WidgetsBinding.instance.addPostFrameCallback((_) => _tick());
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  void _tick() {
    if (!mounted || _busy || _confirming) return;
    final now = _clockNow;
    setState(() => _now = now);
    final session = ref.read(habitTimerProvider)[widget.habit.id];
    if (session != null && session.finishedAt(now)) {
      unawaited(_finish());
    }
  }

  Future<void> _start() async {
    if (_busy) return;
    _busy = true;
    try {
      await ref
          .read(habitTimerProvider.notifier)
          .start(widget.habit, _clockNow);
      if (!mounted) return;
      setState(() => _now = _clockNow);
    } finally {
      _busy = false;
    }
  }

  Future<void> _toggle(HabitTimerState session) async {
    if (_busy) return;
    _busy = true;
    final notifier = ref.read(habitTimerProvider.notifier);
    final now = _clockNow;
    try {
      if (session.running) {
        await notifier.pause(widget.habit.id, now);
      } else {
        await notifier.resume(widget.habit.id, now);
      }
      if (!mounted) return;
      setState(() => _now = now);
    } finally {
      _busy = false;
    }
  }

  /// Logs the elapsed minutes and closes. The `_busy` flag makes double taps,
  /// the ticker and the confirm dialog race into one finish; the finally keeps
  /// a failed finish from wedging the sheet.
  Future<void> _finish() async {
    if (_busy) return;
    _busy = true;
    try {
      await ref
          .read(habitTimerProvider.notifier)
          .finish(widget.habit.id, _clockNow, logCheckin: true);
      if (!mounted) return;
      Navigator.of(context).pop();
    } finally {
      _busy = false;
    }
  }

  Future<void> _finishPressed(HabitTimerState session) async {
    if (_busy || _confirming) return;
    final now = _clockNow;
    if (session.finishedAt(now)) {
      await _finish();
      return;
    }
    final l10n = AppLocalizations.of(context);
    final minutes = session.loggedMinutesAt(now).round();
    _confirming = true;
    final confirmed = await M3EDialog.show<bool>(
      context,
      dialog: M3EDialog(
        title: l10n.timerPartialTitle,
        content: Text(l10n.timerPartialBody(l10n.timerMinutes(minutes))),
        actions: [
          M3EButton(
            key: const ValueKey('timer-cancel'),
            style: M3EButtonStyle.text,
            onPressed: () => Navigator.of(context).pop(false),
            label: Text(l10n.cancel),
          ),
          M3EButton(
            key: const ValueKey('timer-confirm'),
            style: M3EButtonStyle.text,
            onPressed: () => Navigator.of(context).pop(true),
            label: Text(l10n.timerFinish),
          ),
        ],
      ),
    );
    _confirming = false;
    if (confirmed == true && mounted) await _finish();
  }

  /// `mm:ss`; minutes are not wrapped at 60, so a 90-minute goal reads 90:00.
  String _format(Duration d) {
    final minutes = d.inMinutes.toString().padLeft(2, '0');
    final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final session = ref.watch(
      habitTimerProvider.select((sessions) => sessions[widget.habit.id]),
    );
    final target =
        session?.target ??
        Duration(minutes: (widget.habit.targetAmount ?? 0).round());
    final elapsed = session?.elapsedAt(_now) ?? Duration.zero;
    final remaining = session?.remainingAt(_now) ?? target;
    final progress = target <= Duration.zero
        ? 0.0
        : (elapsed.inMicroseconds / target.inMicroseconds).clamp(0.0, 1.0);
    final display = _format(remaining);

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        Text(
          widget.habit.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.typography.emphasized.headlineSmall.copyWith(
            color: theme.colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          l10n.timerMinutes(target.inMinutes),
          style: theme.typography.baseline.bodyMedium.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 20),
        // One semantics node for the ring and its number: the label says what
        // it is, the value says how much is left.
        Semantics(
          label: l10n.timerTitle,
          value: display,
          child: ExcludeSemantics(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SpringWavyProgressBar(
                  circular: true,
                  value: progress,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 16),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      display,
                      key: const ValueKey('timer-remaining'),
                      style: theme.typography.emphasized.displaySmall.copyWith(
                        color: theme.colorScheme.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          runSpacing: 12,
          children: [
            if (session == null)
              M3EButton.icon(
                key: const ValueKey('timer-start'),
                onPressed: _busy ? null : _start,
                icon: const Icon(M3EIcons.play_arrow),
                label: Text(l10n.timerStart),
              )
            else ...[
              AppIconButton(
                key: const ValueKey('timer-toggle'),
                variant: M3EIconButtonVariant.filled,
                icon: Icon(
                  session.running ? M3EIcons.pause : M3EIcons.play_arrow,
                ),
                tooltip: session.running ? l10n.timerPause : l10n.timerResume,
                onPressed: _busy ? null : () => _toggle(session),
              ),
              M3EButton.icon(
                key: const ValueKey('timer-finish'),
                onPressed: _busy ? null : () => _finishPressed(session),
                icon: const Icon(M3EIcons.check),
                label: Text(l10n.timerFinish),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
