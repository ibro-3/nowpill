import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/app_format.dart';
import '../../../core/theme/app_surfaces.dart';
import '../../../l10n/generated/app_localizations.dart';

/// The single trailing control for a measurable habit row.
///
/// Tap logs one unit (or clears the goal once complete), long-press opens the
/// exact-amount entry sheet, and the screen-reader actions add/remove one unit
/// or open exact entry. The pill reads as one button: its fill and label state
/// the progress, and the whole 96x48dp surface is the touch target.
class AmountPill extends StatelessWidget {
  const AmountPill({
    required this.habitName,
    required this.done,
    required this.target,
    required this.complete,
    required this.color,
    required this.onAdd,
    required this.onRemove,
    required this.onClear,
    required this.onOpenEntry,
    super.key,
  });

  final String habitName;
  final double done;
  final double target;
  final bool complete;
  final Color color;
  final VoidCallback onAdd;
  final VoidCallback onRemove;
  final VoidCallback onClear;
  final VoidCallback onOpenEntry;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final progress = target <= 0
        ? (complete ? 1.0 : 0.0)
        : (done / target).clamp(0.0, 1.0).toDouble();
    final progressLabel = l10n.amountProgress(
      formatAmount(done),
      formatAmount(target),
    );
    return Semantics(
      container: true,
      button: true,
      // The fill and its caption restate the label; read the button once.
      excludeSemantics: true,
      label: complete ? l10n.clearGoal(habitName) : progressLabel,
      // excludeSemantics also drops the GestureDetector's actions, so the
      // button's own tap/long-press must be re-exposed here for TalkBack and
      // VoiceOver.
      onTap: complete ? onClear : onAdd,
      onLongPress: onOpenEntry,
      customSemanticsActions: {
        CustomSemanticsAction(label: l10n.editAmount): onOpenEntry,
        CustomSemanticsAction(label: l10n.removeAmount(habitName)): onRemove,
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppShape.pill),
        child: SizedBox(
          width: 96,
          height: 48,
          child: GestureDetector(
            onTap: complete ? onClear : onAdd,
            onLongPress: onOpenEntry,
            behavior: HitTestBehavior.opaque,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: color.withValues(alpha: 0.14)),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FractionallySizedBox(
                    widthFactor: progress,
                    heightFactor: 1,
                    child: ColoredBox(color: color.withValues(alpha: 0.30)),
                  ),
                ),
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: complete
                        ? Icon(
                            M3EIcons.check,
                            size: 20,
                            color: theme.colorScheme.onSurface,
                          )
                        // Scale down rather than overflow when the amount text
                        // grows at large system text sizes.
                        : FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              progressLabel,
                              maxLines: 1,
                              style: theme.typography.baseline.labelMedium
                                  .copyWith(color: theme.colorScheme.onSurface),
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the exact-amount sheet for [habitName] and returns the chosen amount,
/// or null when dismissed.
Future<double?> showAmountEntrySheet(
  BuildContext context, {
  required String habitName,
  required double initial,
  required double target,
}) {
  return M3EBottomSheet.showAdaptive<double>(
    context,
    title: habitName,
    initialValue: M3EBottomSheetValue.expanded,
    builder: (context) => _AmountEntrySheet(
      habitName: habitName,
      initial: initial,
      target: target,
    ),
  );
}

/// Amount entry body: − / field / + around a numeric field, then Save.
class _AmountEntrySheet extends StatefulWidget {
  const _AmountEntrySheet({
    required this.habitName,
    required this.initial,
    required this.target,
  });

  final String habitName;
  final double initial;
  final double target;

  @override
  State<_AmountEntrySheet> createState() => _AmountEntrySheetState();
}

class _AmountEntrySheetState extends State<_AmountEntrySheet> {
  late final TextEditingController _controller;

  /// The pill is a daily amount; ten times the goal is a generous ceiling.
  double get _max => widget.target <= 0 ? 0 : widget.target * 10;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: formatAmount(widget.initial));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// The field's amount, clamped to the allowed range. Empty or invalid
  /// input counts as 0 (which clears the check-in).
  double get _value {
    final parsed = double.tryParse(
      _controller.text.trim().replaceAll(',', '.'),
    );
    return (parsed ?? 0).clamp(0, _max).toDouble();
  }

  void _step(double delta) {
    final next = (_value + delta).clamp(0, _max).toDouble();
    final text = formatAmount(next);
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _save() => Navigator.of(context).pop(_value);

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    // showAdaptive paints the title only in the side-sheet and full-screen
    // presentations; a phone sheet is just the body, so it names the habit
    // itself. The side sheet keeps the title and stays heading-free.
    final namesHabitInBody =
        MediaQuery.sizeOf(context).width <
        theme.bottomSheetTheme.adaptiveSideSheetBreakpoint;
    // The sheet route sits outside the app's Scaffold; text fields and
    // buttons still need a Material ancestor for their ink and text styles.
    return Material(
      type: MaterialType.transparency,
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          if (namesHabitInBody) ...[
            Text(
              widget.habitName,
              key: const ValueKey('amount-entry-habit'),
              style: theme.typography.baseline.titleMedium.copyWith(
                color: theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 4),
          ],
          Text(
            l10n.goalPerDay(formatAmount(widget.target)),
            style: theme.typography.baseline.bodyMedium.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              IconButton(
                key: const ValueKey('amount-entry-minus'),
                tooltip: l10n.decrease,
                onPressed: () => _step(-1),
                icon: const Icon(M3EIcons.remove_circle_outline),
              ),
              Expanded(
                child: TextField(
                  key: const ValueKey('amount-entry-field'),
                  controller: _controller,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                  ],
                  textAlign: TextAlign.center,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _save(),
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    isDense: true,
                    labelText: widget.habitName,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('amount-entry-plus'),
                tooltip: l10n.increase,
                onPressed: () => _step(1),
                icon: const Icon(M3EIcons.add_circle),
              ),
            ],
          ),
          const SizedBox(height: 20),
          FilledButton(
            key: const ValueKey('amount-entry-save'),
            onPressed: _save,
            child: Text(l10n.save),
          ),
        ],
      ),
    );
  }
}
