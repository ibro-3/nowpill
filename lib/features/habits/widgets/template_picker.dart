import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_surfaces.dart';
import '../../../domain/habit_templates.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../habit_icons.dart';

/// Display name for a catalogue template, resolved from its [HabitTemplate.nameKey].
String templateNameFor(AppLocalizations l10n, HabitTemplate template) =>
    switch (template.nameKey) {
      'starterWater' => l10n.starterWater,
      'starterMove' => l10n.starterMove,
      'starterRead' => l10n.starterRead,
      'templateVitamins' => l10n.templateVitamins,
      'templateStretch' => l10n.templateStretch,
      'templateWalk' => l10n.templateWalk,
      'templateMeditate' => l10n.templateMeditate,
      'templateJournal' => l10n.templateJournal,
      'templateScreenFree' => l10n.templateScreenFree,
      'templateStudy' => l10n.templateStudy,
      'templateFocus' => l10n.templateFocus,
      'templatePlanWeek' => l10n.templatePlanWeek,
      'templateShutdown' => l10n.templateShutdown,
      'templateTidy' => l10n.templateTidy,
      'templateWashUp' => l10n.templateWashUp,
      'templateHouseplants' => l10n.templateHouseplants,
      'templateNoSugar' => l10n.templateNoSugar,
      'templateNoScrolling' => l10n.templateNoScrolling,
      _ => template.nameKey,
    };

/// Header label for a template category key.
String templateCategoryNameFor(AppLocalizations l10n, String categoryKey) =>
    switch (categoryKey) {
      'health' => l10n.templateCategoryHealth,
      'mind' => l10n.templateCategoryMind,
      'work' => l10n.templateCategoryWork,
      'home' => l10n.templateCategoryHome,
      'quit' => l10n.templateCategoryQuit,
      _ => categoryKey,
    };

/// Palette color for a template (its [HabitTemplate.colorRole] indexes the
/// shared habit palette).
Color templateColor(HabitTemplate template) =>
    Color(kHabitColors[template.colorRole]);

/// Grouped, scroll-friendly template list shared by onboarding and the habit
/// editor. Tapping a template only *pre-fills* the editor — nothing is
/// created until the user confirms there.
///
/// Renders as a plain [Column] of category sections so it can sit inside any
/// scroll view (the onboarding page or a dialog's scroll area) without
/// nested-scroll pitfalls.
class TemplatePicker extends StatelessWidget {
  const TemplatePicker({
    required this.onPick,
    this.excludeIds = const {},
    super.key,
  });

  /// Called with the tapped template.
  final ValueChanged<HabitTemplate> onPick;

  /// Template ids to hide (e.g. the onboarding starters shown separately).
  final Set<String> excludeIds;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final category in kHabitTemplateCategories) ...[
          if (habitTemplatesForCategory(category)
              .any((t) => !excludeIds.contains(t.id))) ...[
            Padding(
              padding: const EdgeInsets.only(top: 20, bottom: 8),
              child: Text(
                templateCategoryNameFor(l10n, category),
                style: theme.typography.emphasized.titleSmall.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
            for (final template in habitTemplatesForCategory(category))
              if (!excludeIds.contains(template.id))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Semantics(
                    container: true,
                    button: true,
                    label: templateNameFor(l10n, template),
                    child: M3ECard(
                      key: ValueKey('template-${template.id}'),
                      variant: M3ECardVariant.filled,
                      onPressed: () => onPick(template),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      // M3ECard enforces no minimum height; guarantee the
                      // 48dp minimum touch target on the card's row.
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Row(
                          children: [
                            Icon(
                              habitIconForKey(template.iconKey),
                              color: AppSurfaces.graphic(
                                theme.colorScheme,
                                templateColor(template),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                templateNameFor(l10n, template),
                                style: theme.typography.baseline.titleMedium,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
          ],
        ],
      ],
    );
  }
}
