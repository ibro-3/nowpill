import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/motion/shape_morph.dart';
import '../../core/motion/spring_entrance.dart';
import '../../core/motion/spring_press.dart';
import '../../core/theme/app_surfaces.dart';
import '../../core/widgets/chip_hit_area.dart';
import '../../core/widgets/connected_choice_group.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/providers.dart';
import '../../domain/date_utils.dart';
import '../../domain/enums.dart';
import '../../domain/habit_templates.dart';
import '../../l10n/generated/app_localizations.dart';
import 'habit_icons.dart';
import 'habit_providers.dart';
import 'widgets/template_picker.dart';

/// Opens the habit editor sheet. Pass [habit] to edit, or null to create.
/// A [template] pre-fills a *new* habit; nothing is saved until the user
/// confirms with the editor's save button.
Future<void> showHabitEditor(
  BuildContext context, {
  Habit? habit,
  HabitTemplate? template,
}) {
  final l10n = AppLocalizations.of(context);
  return M3EBottomSheet.showAdaptive<void>(
    context,
    title: habit == null ? l10n.newHabit : l10n.editHabit,
    initialValue: M3EBottomSheetValue.expanded,
    expandToFullScreen: true,
    builder: (context) => HabitEditorForm(habit: habit, template: template),
  );
}

class HabitEditorForm extends ConsumerStatefulWidget {
  const HabitEditorForm({this.habit, this.template, super.key});

  final Habit? habit;

  /// Catalogue template to pre-fill a new habit from (ignored when editing).
  final HabitTemplate? template;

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
  late int _targetPerMonth;
  late int _intervalDays;
  DateTime? _reminderTime;
  int? _stackAfterHabitId;
  String? _stackAfterHabitUuid;
  int _stackDelayMinutes = 0;
  late FreezeMode _freezeMode;
  late HabitKind _kind;
  DateTime? _quitDate;
  int? _routineId;
  bool _saving = false;

  bool get _isEdit => widget.habit != null;

  /// Editor-valid ranges for the schedule steppers (local decisions).
  static const int kMonthlyMin = 1;
  static const int kMonthlyMax = 31;
  static const int kIntervalMin = 2;
  static const int kIntervalMax = 14;

  /// Whether the current (build-kind) schedule selection may be saved.
  /// Out-of-range stored values (e.g. from an import) stay invalid until
  /// the user steps them back into range — never silently coerced.
  bool get _scheduleValid {
    if (_kind == HabitKind.quit) return true;
    switch (_scheduleType) {
      case HabitScheduleType.daily:
      case HabitScheduleType.weeklyTarget:
        return true;
      case HabitScheduleType.weekdays:
        return _weekdays.isNotEmpty;
      case HabitScheduleType.monthlyTarget:
        return _targetPerMonth >= kMonthlyMin && _targetPerMonth <= kMonthlyMax;
      case HabitScheduleType.everyNDays:
        return _intervalDays >= kIntervalMin && _intervalDays <= kIntervalMax;
    }
  }

  String? _scheduleValidationMessage(AppLocalizations l10n) {
    if (_scheduleValid) return null;
    switch (_scheduleType) {
      case HabitScheduleType.weekdays:
        return l10n.scheduleValidationWeekdays;
      case HabitScheduleType.monthlyTarget:
        return l10n.scheduleValidationMonthly;
      case HabitScheduleType.everyNDays:
        return l10n.scheduleValidationInterval;
      case HabitScheduleType.daily:
      case HabitScheduleType.weeklyTarget:
        return null;
    }
  }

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
    // Stored values are kept as-is (even out-of-range ones from imports):
    // validation blocks saving until the user fixes them — never coerce.
    _targetPerMonth = h?.targetPerMonth ?? 1;
    _intervalDays = h?.intervalDays ?? 2;
    _reminderTime = h?.reminderTime;
    _stackAfterHabitId = h?.stackAfterHabitId;
    _stackAfterHabitUuid = h?.stackAfterHabitUuid;
    _stackDelayMinutes = h?.stackDelayMinutes ?? 0;
    _freezeMode = h?.freezeMode ?? FreezeMode.auto;
    _kind = h?.kind ?? HabitKind.build;
    _quitDate = _kind == HabitKind.quit
        ? (h?.createdAt.toLocal() ?? DateTime.now())
        : null;
    _routineId = h?.routineId;
  }

  bool _templateApplied = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Applying a template needs the localizations, which may only be read
    // from a dependency ancestor after initState has completed.
    final template = widget.template;
    if (!_templateApplied && widget.habit == null && template != null) {
      _templateApplied = true;
      _applyTemplateFields(template, AppLocalizations.of(context));
    }
  }

  /// Copies a template's fields into the form state. Pure pre-fill: the
  /// habit is only created once the user taps the editor's save button.
  void _applyTemplateFields(HabitTemplate template, AppLocalizations l10n) {
    _name.text = templateNameFor(l10n, template);
    final amount = template.targetAmount;
    _targetAmount.text = amount == null
        ? ''
        : (amount == amount.roundToDouble()
              ? amount.toInt().toString()
              : amount.toString());
    _iconKey = kHabitIcons.any((h) => h.key == template.iconKey)
        ? template.iconKey
        : 'spark';
    _color = kHabitColors[template.colorRole];
    _scheduleType = template.scheduleType;
    _weekdays = (template.weekdays ?? const []).toSet();
    _targetPerWeek = template.targetPerWeek ?? 3;
    _targetPerMonth = template.targetPerMonth ?? 1;
    _intervalDays = template.intervalDays ?? 2;
    _kind = template.kind;
    _quitDate = _kind == HabitKind.quit ? DateTime.now() : null;
  }

  /// Sets (or clears, with null) the stacking parent, keeping the local
  /// id and its cross-device uuid twin in step.
  void _setStackTrigger(Habit? trigger) {
    _stackAfterHabitId = trigger?.id;
    _stackAfterHabitUuid = trigger?.uuid;
  }

  Future<void> _pickTemplate() async {
    final l10n = AppLocalizations.of(context);
    final picked = await M3EDialog.show<HabitTemplate>(
      context,
      dialog: M3EDialog(
        title: l10n.startFromTemplate,
        content: SizedBox(
          height: 440,
          child: SingleChildScrollView(
            child: TemplatePicker(
              onPick: (template) => Navigator.of(context).pop(template),
            ),
          ),
        ),
        actions: [
          M3EButton(
            style: M3EButtonStyle.text,
            label: Text(l10n.cancel),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
    if (picked != null && mounted) {
      setState(() => _applyTemplateFields(picked, l10n));
    }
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
    if (picked == null) return;
    setState(() {
      _quitDate = DateTime(picked.year, picked.month, picked.day);
    });
  }

  Future<void> _pickReminder() async {
    final local = _reminderTime?.toLocal();
    final picked = await M3ETimePicker.show(
      context,
      initialTime: M3ETime(hour: local?.hour ?? 9, minute: local?.minute ?? 0),
    );
    if (picked == null) return;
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
    if (!_scheduleValid) return;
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
    final interval = _scheduleType == HabitScheduleType.everyNDays
        ? _intervalDays
        : null;
    final monthly = _scheduleType == HabitScheduleType.monthlyTarget
        ? _targetPerMonth
        : null;
    final reminderUtc = _reminderTime?.toUtc();
    final amountText = _targetAmount.text.trim().replaceAll(',', '.');
    final parsedAmount = double.tryParse(amountText);
    final targetAmount = !isQuit && parsedAmount != null && parsedAmount > 0
        ? parsedAmount
        : null;
    final createdAt = isQuit && _quitDate != null ? _quitDate!.toUtc() : null;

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
          intervalDays: Value(interval),
          targetPerMonth: Value(monthly),
          reminderTime: Value(reminderUtc),
          stackAfterHabitId: Value(_stackAfterHabitId),
          stackAfterHabitUuid: Value(_stackAfterHabitUuid),
          stackDelayMinutes: Value(
            _stackAfterHabitId == null ? 0 : _stackDelayMinutes,
          ),
          freezeMode: isQuit ? FreezeMode.auto : _freezeMode,
          targetAmount: Value(targetAmount),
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
        intervalDays: interval,
        targetPerMonth: monthly,
        reminderTime: reminderUtc,
        stackAfterHabitId: _stackAfterHabitId,
        stackAfterHabitUuid: _stackAfterHabitUuid,
        stackDelayMinutes: _stackAfterHabitId == null ? 0 : _stackDelayMinutes,
        freezeMode: isQuit ? FreezeMode.auto : _freezeMode,
        targetAmount: targetAmount,
        kind: kind,
        createdAt: createdAt,
      );
    }
    await repo.setHabitRoutine(habitId, _routineId);

    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final scheduleError = _scheduleValidationMessage(l10n);

    // Stacking triggers: active build habits other than this one. A stored
    // trigger that has since been archived stays listed so the current
    // selection still renders (and can be cleared).
    final stackTriggers =
        (ref.watch(activeHabitsProvider).value ?? const <Habit>[])
            .where((h) => h.kind == HabitKind.build && h.id != widget.habit?.id)
            .toList();
    if (_stackAfterHabitId != null &&
        !stackTriggers.any((h) => h.id == _stackAfterHabitId)) {
      final stored = (ref.watch(allHabitsProvider).value ?? const <Habit>[])
          .where((h) => h.id == _stackAfterHabitId)
          .firstOrNull;
      if (stored != null) stackTriggers.add(stored);
    }
    // Delay presets; a stored non-preset delay (e.g. from an import) stays
    // listed so the current selection renders.
    final delayOptions = <int>[0, 5, 15, 30];
    if (!delayOptions.contains(_stackDelayMinutes)) {
      delayOptions
        ..add(_stackDelayMinutes)
        ..sort();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: ListView(
        shrinkWrap: true,
        children: [
          if (!_isEdit) ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: M3EButton.icon(
                key: const ValueKey('editor-start-from-template'),
                onPressed: _pickTemplate,
                style: M3EButtonStyle.tonal,
                icon: const Icon(M3EIcons.auto_awesome),
                label: Text(l10n.startFromTemplate),
              ),
            ),
            const SizedBox(height: 16),
          ],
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
          _SectionLabel(l10n.habitKind, theme),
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
          _SectionLabel(l10n.routine, theme),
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
                ChipHitArea(
                  onTap: () => setState(() => _routineId = null),
                  child: M3EChip(
                    label: l10n.unrouted,
                    type: M3EChipType.filter,
                    selected: _routineId == null,
                    onPressed: () => setState(() => _routineId = null),
                  ),
                ),
                const SizedBox(width: 8),
                for (final routine
                    in ref.watch(allRoutinesProvider).value ??
                        const <Routine>[])
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChipHitArea(
                      onTap: () => setState(() => _routineId = routine.id),
                      child: M3EChip(
                        label: routine.name,
                        type: M3EChipType.filter,
                        selected: _routineId == routine.id,
                        onPressed: () =>
                            setState(() => _routineId = routine.id),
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
          _SectionLabel(l10n.icon, theme),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final h in kHabitIcons)
                _IconChoice(
                  icon: h.icon,
                  label: habitIconLabel(l10n, h.key),
                  selected: _iconKey == h.key,
                  color: Color(_color),
                  onTap: () => setState(() => _iconKey = h.key),
                ),
            ],
          ),
          const SizedBox(height: 20),
          _SectionLabel(l10n.color, theme),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final c in kHabitColors)
                _ColorChoice(
                  color: Color(c),
                  selected: _color == c,
                  onTap: () => setState(() => _color = c),
                ),
            ],
          ),
          if (_kind == HabitKind.quit) ...[
            const SizedBox(height: 20),
            _SectionLabel(l10n.quitDate, theme),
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
                  M3EIconButton(
                    variant: M3EIconButtonVariant.standard,
                    icon: const Icon(M3EIcons.close),
                    tooltip: l10n.clearQuitDate,
                    onPressed: () => setState(() => _quitDate = DateTime.now()),
                  ),
                ],
              ],
            ),
          ],
          if (_kind == HabitKind.build) ...[
            const SizedBox(height: 20),
            _SectionLabel(l10n.schedule, theme),
            const SizedBox(height: 8),
            ConnectedChoiceGroup<HabitScheduleType>(
              values: const [
                HabitScheduleType.daily,
                HabitScheduleType.weekdays,
                HabitScheduleType.weeklyTarget,
                HabitScheduleType.monthlyTarget,
                HabitScheduleType.everyNDays,
              ],
              labels: [
                l10n.scheduleDaily,
                l10n.scheduleWeekdays,
                l10n.scheduleWeekly,
                l10n.scheduleMonthly,
                l10n.scheduleEveryNDays,
              ],
              selected: _scheduleType,
              onChanged: (value) => setState(() => _scheduleType = value),
            ),
            if (_scheduleType == HabitScheduleType.weekdays) ...[
              const SizedBox(height: 12),
              SpringEntrance(
                child: _WeekdayPicker(
                  selected: _weekdays,
                  onToggle: (d) => setState(() {
                    _weekdays.contains(d)
                        ? _weekdays.remove(d)
                        : _weekdays.add(d);
                  }),
                ),
              ),
            ],
            if (_scheduleType == HabitScheduleType.weeklyTarget) ...[
              const SizedBox(height: 12),
              SpringEntrance(
                child: _TargetPicker(
                  value: _targetPerWeek,
                  minValue: 1,
                  maxValue: 7,
                  valueLabel: l10n.goalPerWeek(_targetPerWeek),
                  onChanged: (v) => setState(() => _targetPerWeek = v),
                ),
              ),
            ],
            if (_scheduleType == HabitScheduleType.monthlyTarget) ...[
              const SizedBox(height: 12),
              SpringEntrance(
                child: _TargetPicker(
                  value: _targetPerMonth,
                  minValue: kMonthlyMin,
                  maxValue: kMonthlyMax,
                  valueLabel: l10n.goalPerMonth(_targetPerMonth),
                  onChanged: (v) => setState(() => _targetPerMonth = v),
                ),
              ),
            ],
            if (_scheduleType == HabitScheduleType.everyNDays) ...[
              const SizedBox(height: 12),
              SpringEntrance(
                child: _TargetPicker(
                  value: _intervalDays,
                  minValue: kIntervalMin,
                  maxValue: kIntervalMax,
                  valueLabel: l10n.everyNDays(_intervalDays),
                  showGoalPrefix: false,
                  onChanged: (v) => setState(() => _intervalDays = v),
                ),
              ),
            ],
            if (scheduleError != null) ...[
              const SizedBox(height: 8),
              Semantics(
                container: true,
                liveRegion: true,
                label: scheduleError,
                child: Text(
                  scheduleError,
                  style: theme.typography.baseline.bodySmall.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 20),
            _SectionLabel(l10n.dailyGoal, theme),
            const SizedBox(height: 8),
            M3ETextField(
              controller: _targetAmount,
              label: l10n.dailyGoalHint,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.dailyGoalDesc,
              style: theme.typography.baseline.bodySmall.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 20),
          _SectionLabel(l10n.reminder, theme),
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
                M3EIconButton(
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
            _SectionLabel(l10n.stackAfterHabit, theme),
            const SizedBox(height: 8),
            // 48dp-tall scrollable chip row (ChipHitArea), like the routine
            // picker above — habit names can outgrow a connected group.
            SizedBox(
              height: 48 * MediaQuery.textScalerOf(context).scale(1.0),
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  ChipHitArea(
                    onTap: () => setState(() => _setStackTrigger(null)),
                    child: M3EChip(
                      label: l10n.stackNone,
                      type: M3EChipType.filter,
                      selected: _stackAfterHabitId == null,
                      onPressed: () => setState(() => _setStackTrigger(null)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  for (final trigger in stackTriggers)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChipHitArea(
                        onTap: () => setState(() => _setStackTrigger(trigger)),
                        child: M3EChip(
                          label: trigger.name,
                          type: M3EChipType.filter,
                          selected: _stackAfterHabitId == trigger.id,
                          onPressed: () =>
                              setState(() => _setStackTrigger(trigger)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (_stackAfterHabitId != null) ...[
              const SizedBox(height: 12),
              _SectionLabel(l10n.stackDelay, theme),
              const SizedBox(height: 8),
              // Filter chips (48dp via ChipHitArea) rather than a connected
              // group: the group's buttons are 40dp tall.
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final minutes in delayOptions)
                    ChipHitArea(
                      onTap: () => setState(() => _stackDelayMinutes = minutes),
                      child: M3EChip(
                        label: l10n.stackDelayPreset(minutes),
                        type: M3EChipType.filter,
                        selected: _stackDelayMinutes == minutes,
                        onPressed: () =>
                            setState(() => _stackDelayMinutes = minutes),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 20),
            _SectionLabel(l10n.freezeTokens, theme),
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
              onPressed: _saving || scheduleError != null ? null : _save,
              label: Text(_isEdit ? l10n.save : l10n.addHabit),
            ),
          ),
        ],
      ),
    );
  }

  String _formatTime(DateTime d) {
    final l = d.toLocal();
    return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text, this.theme);
  final String text;
  final M3EThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: theme.typography.emphasized.titleSmall.copyWith(
        color: theme.colorScheme.primary,
      ),
    );
  }
}

class _IconChoice extends StatelessWidget {
  const _IconChoice({
    required this.icon,
    required this.label,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    return Tooltip(
      message: label,
      child: SpringPress(
        child: GestureDetector(
          onTap: onTap,
          // 48dp hit box around the 44dp visual.
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: MorphingShape(
                from: M3EShapeKind.circle,
                to: M3EShapeKind.cookie6Sided,
                active: selected,
                size: 44,
                color: theme.colorScheme.surfaceContainerHigh,
                activeColor: color.withValues(alpha: 0.2),
                childBuilder: (t) => Icon(
                  icon,
                  size: 22 * (0.96 + 0.04 * t),
                  // The wash is a fill; the foreground stays a role color.
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorChoice extends StatelessWidget {
  const _ColorChoice({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    return SpringPress(
      child: GestureDetector(
        onTap: onTap,
        // 48dp hit box around the 36dp swatch.
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color,
                border: Border.all(
                  color: selected
                      ? theme.colorScheme.onSurface
                      : Colors.transparent,
                  width: 2.5,
                ),
              ),
              child: selected
                  ? Icon(
                      M3EIcons.check,
                      size: 18,
                      color: AppSurfaces.onAccent(theme.colorScheme, color),
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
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

/// Bounded stepper for the weekly / monthly / interval schedule goals.
///
/// Bounds only disable the outward direction: an out-of-range stored
/// [value] (e.g. from an import) renders as-is so the editor validation can
/// block saving until the user steps it back into range.
class _TargetPicker extends StatelessWidget {
  const _TargetPicker({
    required this.value,
    required this.minValue,
    required this.maxValue,
    required this.valueLabel,
    required this.onChanged,
    this.showGoalPrefix = true,
  });

  final int value;
  final int minValue;
  final int maxValue;
  final String valueLabel;
  final ValueChanged<int> onChanged;
  final bool showGoalPrefix;

  Widget _stepButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
  }) {
    // 48dp hit area around the tonal icon button (ChipHitArea pattern).
    return ChipHitArea(
      onTap: onPressed ?? () {},
      child: M3EIconButton(
        variant: M3EIconButtonVariant.tonal,
        icon: Icon(icon),
        tooltip: tooltip,
        onPressed: onPressed,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    return Row(
      children: [
        if (showGoalPrefix) ...[
          Text(l10n.goal, style: theme.typography.baseline.bodyMedium),
          const SizedBox(width: 12),
        ],
        _stepButton(
          icon: M3EIcons.remove,
          tooltip: l10n.decrease,
          onPressed: value > minValue ? () => onChanged(value - 1) : null,
        ),
        // Flexible + scale-down: at 360dp (and at large text scales) the
        // fixed buttons plus the full value label exceed the row width —
        // shrink the label instead of overflowing or truncating it.
        Flexible(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                valueLabel,
                maxLines: 1,
                style: theme.typography.baseline.titleMedium,
              ),
            ),
          ),
        ),
        _stepButton(
          icon: M3EIcons.add,
          tooltip: l10n.increase,
          onPressed: value < maxValue ? () => onChanged(value + 1) : null,
        ),
      ],
    );
  }
}
