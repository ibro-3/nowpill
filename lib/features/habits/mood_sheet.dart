import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/app_icon_button.dart';
import '../../l10n/generated/app_localizations.dart';

/// Picks an optional 1–5 mood for a check-in. Returns the mood, 0 to clear
/// an existing mood, or null when cancelled.
Future<int?> showMoodDialog(BuildContext context, {int? currentMood}) async {
  final l10n = AppLocalizations.of(context);
  const icons = [
    M3EIcons.sentiment_very_dissatisfied,
    M3EIcons.sentiment_dissatisfied,
    M3EIcons.sentiment_neutral,
    M3EIcons.sentiment_satisfied,
    M3EIcons.sentiment_very_satisfied,
  ];
  final labels = [l10n.mood1, l10n.mood2, l10n.mood3, l10n.mood4, l10n.mood5];
  return M3EDialog.show<int>(
    context,
    dialog: M3EDialog(
      title: l10n.moodTitle,
      content: Wrap(
        alignment: WrapAlignment.center,
        spacing: 4,
        children: [
          for (var i = 0; i < 5; i++)
            AppIconButton(
              variant: currentMood == i + 1
                  ? M3EIconButtonVariant.tonal
                  : M3EIconButtonVariant.standard,
              icon: Icon(icons[i], size: 28),
              tooltip: labels[i],
              onPressed: () => Navigator.of(context).pop(i + 1),
            ),
        ],
      ),
      actions: [
        if (currentMood != null)
          M3EButton(
            style: M3EButtonStyle.text,
            onPressed: () => Navigator.of(context).pop(0),
            label: Text(l10n.moodClear),
          ),
        M3EButton(
          style: M3EButtonStyle.text,
          onPressed: () => Navigator.of(context).pop(),
          label: Text(l10n.cancel),
        ),
      ],
    ),
  );
}
