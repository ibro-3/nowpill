import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/app_router.dart';
import '../../l10n/generated/app_localizations.dart';
import '../habits/templates_sheet.dart';
import '../planner/planner_sheet.dart';

/// App-bar action that opens the settings route. The single settings entry
/// point on every layout (top-right); shell-level rail settings are removed.
class SettingsAction extends StatelessWidget {
  const SettingsAction({super.key});

  @override
  Widget build(BuildContext context) {
    return M3EIconButton(
      variant: M3EIconButtonVariant.standard,
      icon: const Icon(M3EIcons.settings_outlined),
      tooltip: AppLocalizations.of(context).settings,
      onPressed: () => context.push(AppRoutes.settings),
    );
  }
}

/// App-bar action that opens the archived-habit manager.
class ArchivedHabitsAction extends StatelessWidget {
  const ArchivedHabitsAction({super.key});

  @override
  Widget build(BuildContext context) {
    return M3EIconButton(
      key: const ValueKey('archived-habits-action'),
      variant: M3EIconButtonVariant.standard,
      icon: const Icon(M3EIcons.archive),
      tooltip: AppLocalizations.of(context).archivedHabits,
      onPressed: () => context.push(AppRoutes.archivedHabits),
    );
  }
}

/// App-bar action that opens the template-pack sheet (Habits tab).
class TemplatesAction extends StatelessWidget {
  const TemplatesAction({super.key});

  @override
  Widget build(BuildContext context) {
    return M3EIconButton(
      key: const ValueKey('templates-action'),
      variant: M3EIconButtonVariant.standard,
      icon: const Icon(M3EIcons.library_add),
      tooltip: AppLocalizations.of(context).templatesTitle,
      onPressed: () => showTemplatesSheet(context),
    );
  }
}

/// Opens the month planner as a bottom sheet over the current tab.
class PlannerAction extends StatelessWidget {
  const PlannerAction({super.key});

  @override
  Widget build(BuildContext context) {
    return M3EIconButton(
      variant: M3EIconButtonVariant.standard,
      icon: const Icon(M3EIcons.calendar_month_outlined),
      tooltip: AppLocalizations.of(context).navPlanner,
      onPressed: () => showPlannerSheet(context),
    );
  }
}

/// App-bar action that opens global search (v0.4). Sits beside [SettingsAction]
/// on every primary tab.
class SearchAction extends StatelessWidget {
  const SearchAction({super.key});

  @override
  Widget build(BuildContext context) {
    return M3EIconButton(
      variant: M3EIconButtonVariant.standard,
      icon: const Icon(M3EIcons.search),
      tooltip: AppLocalizations.of(context).search,
      onPressed: () => context.push(AppRoutes.search),
    );
  }
}
