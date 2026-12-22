import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/app_format.dart';
import '../../core/motion/shape_morph.dart';
import '../../core/platform/logged_async_value.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/app_option_picker.dart';
import '../../core/widgets/chip_hit_area.dart';
import '../../core/widgets/connected_choice_group.dart';
import '../../core/widgets/section_label.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/providers.dart';
import '../../domain/date_utils.dart';
import '../../domain/enums.dart';
import '../../l10n/generated/app_localizations.dart';
import 'habit_icons.dart';
import 'habit_providers.dart';

/// Opens the habit editor sheet. Pass [habit] to edit, or null to create.
Future<void> showHabitEditor(BuildContext context, {Habit? habit}) {
  final l10n = AppLocalizations.of(context);
  return M3EBottomSheet.showAdaptive<void>(
    context,
    title: habit == null ? l10n.newHabit : l10n.editHabit,
    initialValue: M3EBottomSheetValue.expanded,
    expandToFullScreen: true,
    builder: (context) => HabitEditorForm(habit: habit),
  );
}

class HabitEditorForm extends ConsumerStatefulWidget {
  const HabitEditorForm({this.habit, super.key});

  final Habit? habit;

  @override
  ConsumerState<HabitEditorForm> createState() => HabitEditorFormState();
}

class HabitEditorFormState extends ConsumerState<HabitEditorForm> {
  late final TextEditingController _name;
  late final TextEditingController _notes;
  late final TextEditingController _targetAmount;
  late String _iconKey;
  late int _color;
  late HabitScheduleType _scheduleType;
  late Set<int> _weekdays;
  late int _targetPerWeek;
  late int _intervalDays;
  late int _monthDay;
  DateTime? _endDate;
  late GoalMode _goalMode;
  bool _timed = false;
  HealthMetric? _healthMetric;
  DateTime? _reminderTime;
  late FreezeMode _freezeMode;
  late HabitKind _kind;
  DateTime? _quitDate;
  int? _routineId;
  String? _stackedAfterUuid;
  bool _saving = false;

  bool get _isEdit => widget.habit != null;

  @override
  void initState() {
    super.initState();
    final h = widget.habit;
    _name = TextEditingController(text: h?.name ?? '');
    _notes = TextEditingController(text: h?.notes ?? '');
    final amount = h?.targetAmount;
    _targetAmount = TextEditingController(
      text: amount == null
          ? ''
          : (amount == amount.roundToDouble()
                ? amount.toInt().toString()
                : amount.toString()),
    );
    _iconKey = h?.iconKey ?? 'spark';
    _color = h?.color ?? kHabitColors.first;
    _scheduleType = h?.scheduleType ?? HabitScheduleType.daily;
    _weekdays = (h?.weekdays ?? const []).toSet();
    _targetPerWeek = h?.targetPerWeek ?? 3;
    _intervalDays = h?.intervalDays ?? 2;
    _monthDay = h?.monthDay ?? 1;
    _endDate = h?.endDate == null ? null : parseDate(h!.endDate!);
    _goalMode = h?.goalMode ?? GoalMode.atLeast;
    _timed = h?.timed ?? false;
    // A timed goal is always at-least; normalize an old/invalid stored pair so
    // the hidden goal-mode choice and the saved value agree.
    if (_timed) _goalMode = GoalMode.atLeast;
    _healthMetric = h?.healthMetric;
    _reminderTime = h?.reminderTime;
    _freezeMode = h?.freezeMode ?? FreezeMode.auto;
    _kind = h?.kind ?? HabitKind.build;
    _quitDate = _kind == HabitKind.quit
        ? (h?.createdAt.toLocal() ?? DateTime.now())
        : null;
    _routineId = h?.routineId;
    _stackedAfterUuid = h?.stackedAfterUuid;
  }

  Future<void> _createRoutine() async {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController();
    final name = await M3EDialog.show<String>(
      context,
      dialog: M3EDialog(
        title: l10n.routineNew,
        content: M3ETextField(
          controller: controller,
          label: l10n.routineName,
          autofocus: true,
        ),
        actions: [
          M3EButton(
            style: M3EButtonStyle.text,
            label: Text(l10n.cancel),
            onPressed: () => Navigator.of(context).pop(),
          ),
          M3EButton(
            key: const ValueKey('routine-save'),
            style: M3EButtonStyle.text,
            label: Text(l10n.save),
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty) return;
    final repo = ref.read(habitRepositoryProvider);
    final existing = await repo.getAllRoutines();
    if (existing.any((r) => r.name.toLowerCase() == name.toLowerCase())) {
      final match = existing.firstWhere(
        (r) => r.name.toLowerCase() == name.toLowerCase(),
      );
      setState(() => _routineId = match.id);
      return;
    }
    final id = await repo.createRoutine(
      name,
      kHabitColors.first,
      sortOrder: existing.isEmpty ? 0 : existing.last.sortOrder + 1,
    );
    if (mounted) setState(() => _routineId = id);
  }

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    _targetAmount.dispose();
    super.dispose();
  }

  Future<void> _pickQuitDate() async {
    final now = DateTime.now();
    final picked = await M3EDatePicker.show(
      context,
      initialDate: _quitDate ?? now,
      firstDate: DateTime(now.year - 20),
      lastDate: now,
    );
    if (!mounted || picked == null) return;
    setState(() {
      _quitDate = DateTime(picked.year, picked.month, picked.day);
    });
  }

  Future<void> _pickEndDate() async {
    final now = DateTime.now();
    final picked = await M3EDatePicker.show(
      context,
      initialDate: _endDate ?? DateTime(now.year, now.month, now.day + 30),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 10),
    );
    if (!mounted || picked == null) return;
    setState(() {
      _endDate = DateTime(picked.year, picked.month, picked.day);
    });
  }

  Future<void> _pickReminder() async {
    final local = _reminderTime?.toLocal();
    final picked = await M3ETimePicker.show(
      context,
      initialTime: M3ETime(hour: local?.hour ?? 9, minute: local?.minute ?? 0),
    );
    if (!mounted || picked == null) return;
    final now = DateTime.now();
    setState(() {
      _reminderTime = DateTime(
        now.year,
        now.month,
        now.day,
        picked.hour,
        picked.minute,
      );
    });
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || _saving) return;
    if (_scheduleType == HabitScheduleType.weekdays && _weekdays.isEmpty) {
      return;
    }
    setState(() => _saving = true);

    final repo = ref.read(habitRepositoryProvider);
    // Kind is locked once a habit has history: converting past check-ins into
    // clean days would silently rewrite the meaning of its streak.
    var kind = _kind;
    if (_isEdit && widget.habit!.kind != kind) {
      final id = widget.habit!.id;
      if ((await repo.getCheckins(id)).isNotEmpty ||
          (await repo.getRelapses(id)).isNotEmpty) {
        kind = widget.habit!.kind;
      }
    }
    final isQuit = kind == HabitKind.quit;
    final notes = _notes.text.trim().isEmpty ? null : _notes.text.trim();
    final weekdays = _scheduleType == HabitScheduleType.weekdays
        ? (_weekdays.toList()..sort())
        : null;
    final target = _scheduleType == HabitScheduleType.weeklyTarget
        ? _targetPerWeek
        : null;
    final reminderUtc = _reminderTime?.toUtc();
    final amountText = _targetAmount.text.trim().replaceAll(',', '.');
    final parsedAmount = double.tryParse(amountText);
    final targetAmount = !isQuit && parsedAmount != null && parsedAmount > 0
        ? parsedAmount
        : null;
    final intervalDays = _scheduleType == HabitScheduleType.intervalDays
        ? _intervalDays
        : null;
    final monthDay = _scheduleType == HabitScheduleType.monthlyDays
        ? _monthDay
        : null;
    final endDate = _endDate == null ? null : formatDate(_endDate!);
    // atMost only has meaning day-based with a numeric goal; weekly-target
    // replay keeps atLeast semantics (see plan).
    final goalMode =
        targetAmount != null && _scheduleType != HabitScheduleType.weeklyTarget
        ? _goalMode
        : GoalMode.atLeast;
    // Timed goals only exist for build habits with a numeric, non-weekly goal
    // judged at-least (targetAmount is then the duration in minutes). This
    // invariant is UI-enforced only: import/sync never normalize it, so
    // consumers must guard.
    final timed =
        !isQuit &&
        targetAmount != null &&
        _scheduleType != HabitScheduleType.weeklyTarget &&
        _goalMode == GoalMode.atLeast &&
        _timed;
    // Health auto check-in needs a numeric daily goal to compare against.
    final healthMetric = !isQuit && targetAmount != null ? _healthMetric : null;
    // createdAt doubles as a quit habit's clean-day anchor. A null quit date
    // means "leave it alone": the edit branch keeps the stored anchor, and a
    // new habit lets the repository stamp now.
    final createdAt = isQuit && _quitDate != null ? _quitDate!.toUtc() : null;
    // Persist the effective displayed selection, not the raw picker state:
    // a stored trigger that is no longer offered (archived, deleted, or self)
    // displays as None above, so saving must clear the link instead of
    // silently re-saving the hidden uuid. Eligibility is re-checked against
    // the stored row (mirroring the picker's filter) rather than the
    // possibly-still-loading options stream.
    var stackedAfterUuid = _stackedAfterUuid;
    if (stackedAfterUuid != null) {
      Habit? trigger;
      for (final h in await repo.getAll()) {
        if (h.uuid == stackedAfterUuid) {
          trigger = h;
          break;
        }
      }
      if (trigger == null ||
          trigger.archivedAt != null ||
          trigger.id == widget.habit?.id) {
        stackedAfterUuid = null;
      }
    }

    int habitId;
    if (_isEdit) {
      habitId = widget.habit!.id;
      await repo.update(
        widget.habit!.copyWith(
          name: name,
          notes: Value(notes),
          iconKey: _iconKey,
          color: _color,
          scheduleType: _scheduleType,
          weekdays: Value(weekdays),
          targetPerWeek: Value(target),
          reminderTime: Value(reminderUtc),
          freezeMode: isQuit ? FreezeMode.auto : _freezeMode,
          targetAmount: Value(targetAmount),
          intervalDays: Value(intervalDays),
          monthDay: Value(monthDay),
          endDate: Value(endDate),
          goalMode: goalMode,
          timed: timed,
          stackedAfterUuid: Value(stackedAfterUuid),
          healthMetric: Value(healthMetric),
          kind: kind,
          createdAt: createdAt ?? widget.habit!.createdAt,
        ),
      );
    } else {
      habitId = await repo.create(
        name: name,
        color: _color,
        notes: notes,
        iconKey: _iconKey,
        scheduleType: _scheduleType,
        weekdays: weekdays,
        targetPerWeek: target,
        reminderTime: reminderUtc,
        freezeMode: isQuit ? FreezeMode.auto : _freezeMode,
        targetAmount: targetAmount,
        kind: kind,
        createdAt: createdAt,
        intervalDays: intervalDays,
        monthDay: monthDay,
        endDate: endDate,
        goalMode: goalMode,
        timed: timed,
        stackedAfterUuid: stackedAfterUuid,
        healthMetric: healthMetric,
      );
    }
    await repo.setHabitRoutine(habitId, _routineId);

    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final parsedTarget = double.tryParse(
      _targetAmount.text.trim().replaceAll(',', '.'),
    );
    // The timed switch only makes sense where the saved guard can hold:
    // a build habit with a positive goal on a non-weekly schedule.
    final canTime =
        _kind == HabitKind.build &&
        _scheduleType != HabitScheduleType.weeklyTarget &&
        parsedTarget != null &&
        parsedTarget > 0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: ListView(
        shrinkWrap: true,
        children: [
          M3ETextField(
            controller: _name,
            label: l10n.habitName,
            autofocus: !_isEdit,
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 16),
          M3ETextField(
            controller: _notes,
            label: l10n.notes,
            maxLines: 2,
            minLines: 1,
          ),
          const SizedBox(height: 20),
          SectionLabel(l10n.habitKind, theme),
          const SizedBox(height: 8),
          ConnectedChoiceGroup<HabitKind>(
            values: HabitKind.values,
            labels: [l10n.kindBuild, l10n.kindQuit],
            selected: _kind,
            onChanged: (value) => setState(() => _kind = value),
          ),
          const SizedBox(height: 8),
          Text(
            _kind == HabitKind.quit ? l10n.kindQuitDesc : l10n.kindBuildDesc,
            style: theme.typography.baseline.bodySmall.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          SectionLabel(l10n.routine, theme),
          const SizedBox(height: 8),
          Text(
            l10n.routinePickerHint,
            style: theme.typography.baseline.bodySmall.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 48 * MediaQuery.textScalerOf(context).scale(1.0),
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final routine
                    in ref.watch(allRoutinesProvider).loggedValue ??
                        const <Routine>[])
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChipHitArea(
                      onTap: () => setState(
                        () => _routineId = _routineId == routine.id
                            ? null
                            : routine.id,
                      ),
                      child: M3EChip(
                        label: routine.name,
                        type: M3EChipType.filter,
                        selected: _routineId == routine.id,
                        onPressed: () => setState(
                          () => _routineId = _routineId == routine.id
                              ? null
                              : routine.id,
                        ),
                      ),
                    ),
                  ),
                ChipHitArea(
                  onTap: _createRoutine,
                  child: M3EChip(
                    label: l10n.routineNew,
                    type: M3EChipType.assist,
                    leading: const Icon(M3EIcons.add, size: 18),
                    onPressed: _createRoutine,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SectionLabel(l10n.stackAfter, theme),
          const SizedBox(height: 8),
          SizedBox(
            height: 48 * MediaQuery.textScalerOf(context).scale(1.0),
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                ChipHitArea(
                  onTap: () => setState(() => _stackedAfterUuid = null),
                  child: M3EChip(
                    label: l10n.stackAfterNone,
                    type: M3EChipType.filter,
                    selected: _stackedAfterUuid == null,
                    onPressed: () => setState(() => _stackedAfterUuid = null),
                  ),
                ),
                const SizedBox(width: 8),
                for (final other
                    in ref.watch(activeHabitsProvider).loggedValue ??
                        const <Habit>[])
                  if (other.id != widget.habit?.id)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChipHitArea(
                        onTap: () =>
                            setState(() => _stackedAfterUuid = other.uuid),
                        child: M3EChip(
                          label: other.name,
                          type: M3EChipType.filter,
                          selected: _stackedAfterUuid == other.uuid,
                          onPressed: () =>
                              setState(() => _stackedAfterUuid = other.uuid),
                        ),
                      ),
                    ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          M3EList(
            itemCount: 2,
            // Inside M3EList taps are mediated by the list, not the row.
            onTap: (index) async {
              if (index == 0) {
                final picked = await showAppOptionPicker<String>(
                  context,
                  title: l10n.icon,
                  options: [for (final choice in kHabitIcons) choice.key],
                  selected: _iconKey,
                  labelOf: (key) => habitIconLabel(l10n, key),
                  previewOf: (key) => KeyedSubtree(
                    key: const ValueKey('option-preview'),
                    child: _previewBadge(key, _color),
                  ),
                );
                if (picked != null) setState(() => _iconKey = picked);
              } else {
                final picked = await showAppOptionPicker<int>(
                  context,
                  title: l10n.color,
                  options: kHabitColors,
                  selected: _color,
                  labelOf: (color) =>
                      '#${color.toRadixString(16).substring(2).toUpperCase()}',
                  previewOf: (color) => KeyedSubtree(
                    key: const ValueKey('option-preview'),
                    child: _previewBadge(_iconKey, color),
                  ),
                );
                if (picked != null) setState(() => _color = picked);
              }
            },
            itemBuilder: (context, index) => index == 0
                ? M3EListItem(
                    headline: l10n.icon,
                    leading: Icon(
                      habitIconForKey(_iconKey),
                      color: Color(_color),
                    ),
                    trailing: const Icon(M3EIcons.chevron_right),
                  )
                : M3EListItem(
                    headline: l10n.color,
                    leading: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(_color),
                      ),
                    ),
                    trailing: const Icon(M3EIcons.chevron_right),
                  ),
          ),
          if (_kind == HabitKind.quit) ...[
            const SizedBox(height: 20),
            SectionLabel(l10n.quitDate, theme),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: M3EButton.icon(
                    onPressed: _pickQuitDate,
                    style: M3EButtonStyle.tonal,
                    icon: const Icon(M3EIcons.calendar_today),
                    label: Text(
                      _quitDate == null
                          ? l10n.setQuitDate
                          : formatDate(_quitDate!),
                    ),
                  ),
                ),
                if (_quitDate != null) ...[
                  const SizedBox(width: 8),
                  AppIconButton(
                    variant: M3EIconButtonVariant.standard,
                    icon: const Icon(M3EIcons.close),
                    tooltip: l10n.clearQuitDate,
                    onPressed: () => setState(() => _quitDate = null),
                  ),
                ],
              ],
            ),
          ],
          if (_kind == HabitKind.build) ...[
            const SizedBox(height: 20),
            SectionLabel(l10n.schedule, theme),
            const SizedBox(height: 8),
            ConnectedChoiceGroup<HabitScheduleType>(
              values: HabitScheduleType.values,
              labels: [
                l10n.scheduleDaily,
                l10n.scheduleWeekdays,
                l10n.scheduleWeekly,
                l10n.scheduleInterval,
                l10n.scheduleMonthly,
              ],
              selected: _scheduleType,
              onChanged: (value) => setState(() => _scheduleType = value),
            ),
            if (_scheduleType == HabitScheduleType.weekdays) ...[
              const SizedBox(height: 12),
              _WeekdayPicker(
                selected: _weekdays,
                onToggle: (d) => setState(() {
                  _weekdays.contains(d)
                      ? _weekdays.remove(d)
                      : _weekdays.add(d);
                }),
              ),
            ],
            if (_scheduleType == HabitScheduleType.weeklyTarget) ...[
              const SizedBox(height: 12),
              _TargetPicker(
                value: _targetPerWeek,
                onChanged: (v) => setState(() => _targetPerWeek = v),
              ),
            ],
            if (_scheduleType == HabitScheduleType.intervalDays) ...[
              const SizedBox(height: 12),
              _CountPicker(
                label: l10n.scheduleEveryDays(_intervalDays),
                value: _intervalDays,
                min: 2,
                max: 30,
                onChanged: (v) => setState(() => _intervalDays = v),
              ),
            ],
            if (_scheduleType == HabitScheduleType.monthlyDays) ...[
              const SizedBox(height: 12),
              _CountPicker(
                label: l10n.scheduleMonthDay(_monthDay),
                value: _monthDay,
                min: 1,
                max: 28,
                onChanged: (v) => setState(() => _monthDay = v),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: M3EButton.icon(
                    onPressed: _pickEndDate,
                    style: M3EButtonStyle.tonal,
                    icon: const Icon(M3EIcons.event),
                    label: Text(
                      _endDate == null
                          ? l10n.noEndDate
                          : '${l10n.endDate}: ${formatDate(_endDate!)}',
                    ),
                  ),
                ),
                if (_endDate != null) ...[
                  const SizedBox(width: 8),
                  AppIconButton(
                    variant: M3EIconButtonVariant.standard,
                    icon: const Icon(M3EIcons.close),
                    tooltip: l10n.endDateClear,
                    onPressed: () => setState(() => _endDate = null),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 20),
            SectionLabel(l10n.dailyGoal, theme),
            const SizedBox(height: 8),
            M3ETextField(
              controller: _targetAmount,
              label: l10n.dailyGoalHint,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              // The timed switch depends on whether a valid target is set.
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.dailyGoalDesc,
              style: theme.typography.baseline.bodySmall.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            // The goal-mode choice is hidden only while the timed switch is
            // actually on (it is at-least by definition); if the target is
            // cleared the switch disappears and the choice comes back.
            if (_scheduleType != HabitScheduleType.weeklyTarget &&
                !(_timed && canTime)) ...[
              const SizedBox(height: 12),
              ConnectedChoiceGroup<GoalMode>(
                values: GoalMode.values,
                labels: [l10n.goalModeAtLeast, l10n.goalModeAtMost],
                selected: _goalMode,
                onChanged: (value) => setState(() => _goalMode = value),
              ),
            ],
            if (canTime) ...[
              const SizedBox(height: 12),
              // One merged node: the visible title, the hint and the switch's
              // toggle state are announced together, so the label is not
              // repeated and the switch is never an unlabeled toggle.
              MergeSemantics(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.timedGoal,
                            style: theme.typography.baseline.titleMedium,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            l10n.timedGoalHint,
                            style: theme.typography.baseline.bodySmall.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    M3ESwitch(
                      key: const ValueKey('timed-goal'),
                      value: _timed,
                      onChanged: (value) => setState(() {
                        _timed = value;
                        // Timed goals are at-least only; the goal-mode choice
                        // is hidden while the switch is on.
                        if (value) _goalMode = GoalMode.atLeast;
                      }),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 20),
            SectionLabel(l10n.healthAutoCheckin, theme),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, value) in [
                  (l10n.healthMetricNone, null),
                  (l10n.healthMetricSteps, HealthMetric.steps),
                  (
                    l10n.healthMetricActiveCalories,
                    HealthMetric.activeCalories,
                  ),
                  (l10n.healthMetricSleep, HealthMetric.sleep),
                  (l10n.healthMetricWorkout, HealthMetric.workoutMinutes),
                  (l10n.healthMetricDistance, HealthMetric.distance),
                ])
                  ChipHitArea(
                    onTap: () => setState(() => _healthMetric = value),
                    child: M3EChip(
                      label: label,
                      type: M3EChipType.filter,
                      selected: _healthMetric == value,
                      onPressed: () => setState(() => _healthMetric = value),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              switch (_healthMetric) {
                HealthMetric.sleep => l10n.healthMetricSleepHint,
                HealthMetric.workoutMinutes => l10n.healthMetricWorkoutHint,
                HealthMetric.distance => l10n.healthMetricDistanceHint,
                _ => l10n.healthMetricHint,
              },
              style: theme.typography.baseline.bodySmall.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 20),
          SectionLabel(l10n.reminder, theme),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: M3EButton.icon(
                  onPressed: _pickReminder,
                  style: M3EButtonStyle.tonal,
                  icon: const Icon(M3EIcons.notifications),
                  label: Text(
                    _reminderTime == null
                        ? l10n.setReminder
                        : _formatTime(_reminderTime!),
                  ),
                ),
              ),
              if (_reminderTime != null) ...[
                const SizedBox(width: 8),
                AppIconButton(
                  variant: M3EIconButtonVariant.standard,
                  icon: const Icon(M3EIcons.close),
                  tooltip: l10n.clearReminder,
                  onPressed: () => setState(() => _reminderTime = null),
                ),
              ],
            ],
          ),
          if (_kind == HabitKind.build) ...[
            const SizedBox(height: 20),
            SectionLabel(l10n.freezeTokens, theme),
            const SizedBox(height: 8),
            ConnectedChoiceGroup<FreezeMode>(
              values: FreezeMode.values,
              labels: [l10n.freezeAuto, l10n.freezeManual],
              selected: _freezeMode,
              onChanged: (value) => setState(() => _freezeMode = value),
            ),
            const SizedBox(height: 8),
            Text(
              _freezeMode == FreezeMode.auto
                  ? l10n.freezeAutoDesc
                  : l10n.freezeManualDesc,
              style: theme.typography.baseline.bodySmall.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 28),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: M3EButton(
              onPressed: _saving ? null : _save,
              label: Text(_isEdit ? l10n.save : l10n.addHabit),
            ),
          ),
        ],
      ),
    );
  }

  /// The habit badge shown in the icon and colour pickers: the chosen icon on
  /// a wash of the chosen colour.
  Widget _previewBadge(String iconKey, int color) {
    final theme = M3ETheme.of(context);
    final habitColor = Color(color);
    return Center(
      child: MorphingShape(
        from: M3EShapeKind.cookie6Sided,
        to: M3EShapeKind.cookie9Sided,
        active: true,
        size: 64,
        color: habitColor.withValues(alpha: 0.18),
        activeColor: habitColor.withValues(alpha: 0.28),
        childBuilder: (t) => Icon(
          habitIconForKey(iconKey),
          size: 30,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  String _formatTime(DateTime d) {
    final l = d.toLocal();
    return AppFormat.timeOfDay(context, l.hour * 60 + l.minute);
  }
}

class _WeekdayPicker extends StatelessWidget {
  const _WeekdayPicker({required this.selected, required this.onToggle});

  final Set<int> selected;
  final ValueChanged<int> onToggle;

  @override
  Widget build(BuildContext context) {
    const labels = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    // Wrap instead of Row: seven chips overflowed at 320dp. Each gets a 48dp
    // box so the row has room for M3's minimum target height.
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      alignment: WrapAlignment.center,
      children: [
        for (var d = 1; d <= 7; d++)
          ChipHitArea(
            onTap: () => onToggle(d),
            child: M3EChip(
              label: labels[d - 1],
              type: M3EChipType.filter,
              selected: selected.contains(d),
              onPressed: () => onToggle(d),
            ),
          ),
      ],
    );
  }
}

/// Bounded −/+ stepper for interval cadence and month day, mirroring
/// [_TargetPicker]'s targets and labels.
class _CountPicker extends StatelessWidget {
  const _CountPicker({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(label, style: theme.typography.baseline.bodyMedium),
        ),
        AppIconButton(
          variant: M3EIconButtonVariant.tonal,
          icon: const Icon(M3EIcons.remove),
          tooltip: l10n.decrease,
          onPressed: value > min ? () => onChanged(value - 1) : null,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text('$value', style: theme.typography.baseline.titleMedium),
        ),
        AppIconButton(
          variant: M3EIconButtonVariant.tonal,
          icon: const Icon(M3EIcons.add),
          tooltip: l10n.increase,
          onPressed: value < max ? () => onChanged(value + 1) : null,
        ),
      ],
    );
  }
}

class _TargetPicker extends StatelessWidget {
  const _TargetPicker({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    return Row(
      children: [
        Text(l10n.goal, style: theme.typography.baseline.bodyMedium),
        const SizedBox(width: 12),
        AppIconButton(
          variant: M3EIconButtonVariant.tonal,
          icon: const Icon(M3EIcons.remove),
          tooltip: l10n.decrease,
          onPressed: value > 1 ? () => onChanged(value - 1) : null,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            l10n.goalPerWeek(value),
            style: theme.typography.baseline.titleMedium,
          ),
        ),
        AppIconButton(
          variant: M3EIconButtonVariant.tonal,
          icon: const Icon(M3EIcons.add),
          tooltip: l10n.increase,
          onPressed: value < 7 ? () => onChanged(value + 1) : null,
        ),
      ],
    );
  }
}
