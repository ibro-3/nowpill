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
    return _AppBarAction(
      icon: M3EIcons.settings_outlined,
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
    return _AppBarAction(
      actionKey: const ValueKey('archived-habits-action'),
      icon: M3EIcons.archive,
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
    return _AppBarAction(
      actionKey: const ValueKey('templates-action'),
      icon: M3EIcons.library_add,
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
    return _AppBarAction(
      icon: M3EIcons.calendar_month_outlined,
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
    return _AppBarAction(
      icon: M3EIcons.search,
      tooltip: AppLocalizations.of(context).search,
      onPressed: () => context.push(AppRoutes.search),
    );
  }
}

/// One icon-only app-bar action with a full 48x48dp target.
///
/// M3E paints a 40dp icon-button face and leaves the gesture on that face even
/// though the surrounding slot is 48dp. Filling an explicit 48dp box (with
/// [M3EIconButton.matchParentConstraints]) makes the whole slot tappable, as
/// M3 requires. [MergeSemantics] folds the tooltip label into the tappable
/// node so screen readers announce the action instead of an unnamed button.
class _AppBarAction extends StatelessWidget {
  const _AppBarAction({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.actionKey,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final Key? actionKey;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: SizedBox(
        width: 48,
        height: 48,
        child: M3EIconButton(
          key: actionKey,
          variant: M3EIconButtonVariant.standard,
          matchParentConstraints: true,
          icon: Icon(icon),
          tooltip: tooltip,
          onPressed: onPressed,
        ),
      ),
    );
  }
}
