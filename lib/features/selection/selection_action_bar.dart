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
    this.onArchive,
    this.onMove,
    super.key,
  });

  final int count;
  final String primaryLabel;
  final IconData icon;
  final VoidCallback onPrimary;
  final VoidCallback onDelete;
  final VoidCallback onClear;

  /// Optional secondary actions shown in the overflow menu.
  final VoidCallback? onArchive;
  final VoidCallback? onMove;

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
            if (onArchive != null || onMove != null) ...[
              const SizedBox(width: 8),
              MenuAnchor(
                builder: (context, controller, child) => AppIconButton(
                  key: const ValueKey('bulk-overflow'),
                  variant: M3EIconButtonVariant.standard,
                  icon: const Icon(M3EIcons.more_vert),
                  tooltip: MaterialLocalizations.of(context).showMenuTooltip,
                  onPressed: () => controller.isOpen
                      ? controller.close()
                      : controller.open(),
                ),
                menuChildren: [
                  if (onArchive != null)
                    MenuItemButton(
                      key: const ValueKey('bulk-archive'),
                      leadingIcon: const Icon(M3EIcons.archive),
                      onPressed: onArchive,
                      child: Text(l10n.bulkArchive),
                    ),
                  if (onMove != null)
                    MenuItemButton(
                      key: const ValueKey('bulk-move'),
                      leadingIcon: const Icon(M3EIcons.drive_file_move),
                      onPressed: onMove,
                      child: Text(l10n.bulkMoveToRoutine),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
