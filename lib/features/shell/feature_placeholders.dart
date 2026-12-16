import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/app_router.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../l10n/generated/app_localizations.dart';
import '../habits/templates_sheet.dart';
import '../planner/planner_sheet.dart';

/// Opens the settings route (the single settings entry point on every
/// layout; shell-level rail settings are removed).
void openSettings(BuildContext context) => context.push(AppRoutes.settings);

/// Opens the archived-habit manager.
void openArchivedHabits(BuildContext context) =>
    context.push(AppRoutes.archivedHabits);

/// Opens the template-pack sheet.
void openTemplates(BuildContext context) => showTemplatesSheet(context);

/// Opens the month planner and, after a pick, brings the user to Today
/// (read-only for an off day).
Future<void> openPlanner(BuildContext context) async {
  final picked = await showPlannerSheet(context);
  if (picked && context.mounted) context.go(AppRoutes.today);
}

/// Opens global search.
void openSearch(BuildContext context) => context.push(AppRoutes.search);

/// App-bar action that opens the settings route.
class SettingsAction extends StatelessWidget {
  const SettingsAction({super.key});

  @override
  Widget build(BuildContext context) {
    return AppIconButton(
      icon: const Icon(M3EIcons.settings_outlined),
      tooltip: AppLocalizations.of(context).settings,
      onPressed: () => openSettings(context),
    );
  }
}

/// App-bar action that opens global search (v0.4).
class SearchAction extends StatelessWidget {
  const SearchAction({super.key});

  @override
  Widget build(BuildContext context) {
    return AppIconButton(
      icon: const Icon(M3EIcons.search),
      tooltip: AppLocalizations.of(context).search,
      onPressed: () => openSearch(context),
    );
  }
}
