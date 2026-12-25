import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/app_icon_button.dart';
import '../../data/repositories/daily_notes_repository.dart';
import '../../l10n/generated/app_localizations.dart';
import 'daily_note_providers.dart';

/// Editor for a standalone daily mood and journal entry. Shown as a modal
/// sheet; [date] is the local calendar day (`yyyy-MM-dd`).
class DailyNoteSheet extends ConsumerStatefulWidget {
  const DailyNoteSheet({super.key, required this.date});

  final String date;

  @override
  ConsumerState<DailyNoteSheet> createState() => _DailyNoteSheetState();
}

class _DailyNoteSheetState extends ConsumerState<DailyNoteSheet> {
  static const _icons = [
    M3EIcons.sentiment_very_dissatisfied,
    M3EIcons.sentiment_dissatisfied,
    M3EIcons.sentiment_neutral,
    M3EIcons.sentiment_satisfied,
    M3EIcons.sentiment_very_satisfied,
  ];

  int? _mood;
  late final TextEditingController _noteController;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _noteController = TextEditingController();
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final note = _noteController.text.trim();
    final mood = _mood;
    if (mood == null && note.isEmpty) {
      await ref.read(dailyNotesRepositoryProvider).delete(widget.date);
    } else {
      await ref
          .read(dailyNotesRepositoryProvider)
          .upsert(
            date: widget.date,
            mood: mood,
            note: note.isEmpty ? null : note,
          );
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _clear() async {
    await ref.read(dailyNotesRepositoryProvider).delete(widget.date);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = M3ETheme.of(context);
    final existing = ref.watch(dailyNotesSnapshotProvider).value;
    if (!_loaded && existing != null) {
      _loaded = true;
      for (final row in existing) {
        if (row.date == widget.date) {
          _mood = row.mood;
          _noteController.text = row.note ?? '';
          break;
        }
      }
    }
    final labels = [l10n.mood1, l10n.mood2, l10n.mood3, l10n.mood4, l10n.mood5];

    return SafeArea(
      child: SingleChildScrollView(
        // The modal sheet does not offset for the keyboard (same reason
        // planner_sheet pads the inset manually); without this the note
        // field and Save land behind the keyboard on a real device.
        padding: EdgeInsets.fromLTRB(
          24,
          16,
          24,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.date, style: theme.typography.baseline.titleLarge),
            const SizedBox(height: 4),
            Text(
              l10n.journalMoodPrompt,
              style: theme.typography.baseline.bodyMedium,
            ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 4,
              children: [
                for (var i = 0; i < 5; i++)
                  AppIconButton(
                    variant: _mood == i + 1
                        ? M3EIconButtonVariant.tonal
                        : M3EIconButtonVariant.standard,
                    icon: Icon(_icons[i], size: 28),
                    tooltip: labels[i],
                    onPressed: () =>
                        setState(() => _mood = _mood == i + 1 ? null : i + 1),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            M3ETextField(
              controller: _noteController,
              label: l10n.journalNoteHint,
              minLines: 1,
              maxLines: 4,
              maxLength: 4000,
              showCounter: false,
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (_mood != null || _noteController.text.isNotEmpty)
                  M3EButton(
                    style: M3EButtonStyle.text,
                    onPressed: _clear,
                    label: Text(l10n.journalClear),
                  ),
                const SizedBox(width: 8),
                M3EButton(onPressed: _save, label: Text(l10n.save)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens [DailyNoteSheet] for [date] as a modal bottom sheet.
Future<void> showDailyNoteSheet(BuildContext context, {required String date}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => DailyNoteSheet(date: date),
  );
}
