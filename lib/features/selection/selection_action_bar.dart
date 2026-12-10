import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/app_icon_button.dart';
import '../../l10n/generated/app_localizations.dart';

/// Contextual action bar shown while a list is in multi-select mode.
class SelectionActionBar extends StatelessWidget {
  const SelectionActionBar({
    required this.count,
    required this.primaryLabel,
    required this.icon,
    required this.onPrimary,
    required this.onDelete,
    required this.onClear,
    super.key,
  });

  final int count;
  final String primaryLabel;
  final IconData icon;
  final VoidCallback onPrimary;
  final VoidCallback onDelete;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            AppIconButton(
              variant: M3EIconButtonVariant.standard,
              icon: const Icon(M3EIcons.close),
              tooltip: l10n.clearSelection,
              onPressed: onClear,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                l10n.bulkSelected(count),
                overflow: TextOverflow.ellipsis,
                style: theme.typography.emphasized.titleSmall,
              ),
            ),
            AppIconButton(
              variant: M3EIconButtonVariant.tonal,
              icon: Icon(icon),
              tooltip: primaryLabel,
              onPressed: onPrimary,
            ),
            const SizedBox(width: 8),
            AppIconButton(
              variant: M3EIconButtonVariant.standard,
              icon: const Icon(M3EIcons.delete_outline),
              tooltip: l10n.bulkDelete,
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }
}
