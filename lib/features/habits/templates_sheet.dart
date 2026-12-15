import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_surfaces.dart';
import '../../data/repositories/providers.dart';
import '../../l10n/generated/app_localizations.dart';
import 'templates.dart';

/// Opens the template-pack sheet: each pack is a routine plus its habits,
/// applied in one go through [applyTemplate].
Future<void> showTemplatesSheet(BuildContext context) {
  final l10n = AppLocalizations.of(context);
  return M3EBottomSheet.showAdaptive<void>(
    context,
    title: l10n.templatesTitle,
    initialValue: M3EBottomSheetValue.expanded,
    builder: (sheetContext) => _TemplatesSheet(parentContext: context),
  );
}

class _TemplatesSheet extends ConsumerWidget {
  const _TemplatesSheet({required this.parentContext});

  /// Context below the sheet, used for the confirmation snackbar after the
  /// sheet pops.
  final BuildContext parentContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final packs = templatePacks(l10n);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        for (var i = 0; i < packs.length; i++) ...[
          M3ECard(
            variant: M3ECardVariant.filled,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        packs[i].title,
                        style: theme.typography.emphasized.titleMedium.copyWith(
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                    if (packs[i].challengeDays != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.tertiaryContainer,
                          borderRadius: BorderRadius.circular(AppShape.pill),
                        ),
                        child: Text(
                          l10n.templateChallenge(packs[i].challengeDays!),
                          style: theme.typography.emphasized.labelSmall
                              .copyWith(
                                color: theme.colorScheme.onTertiaryContainer,
                              ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  packs[i].habits.map((h) => h.name).join(' · '),
                  style: theme.typography.baseline.bodySmall.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: M3EButton.tonal(
                    key: ValueKey('template-add-$i'),
                    onPressed: () async {
                      final added = await applyTemplate(
                        ref.read(habitRepositoryProvider),
                        packs[i],
                      );
                      if (!context.mounted) return;
                      Navigator.of(context).pop();
                      if (parentContext.mounted) {
                        M3ESnackbar.show(
                          parentContext,
                          message: l10n.templateAdded(added),
                        );
                      }
                    },
                    child: Text(l10n.add),
                  ),
                ),
              ],
            ),
          ),
          if (i < packs.length - 1) const SizedBox(height: 12),
        ],
      ],
    );
  }
}
