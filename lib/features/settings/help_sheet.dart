import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/layout/adaptive_sheet.dart';
import '../../core/motion/spring_entrance.dart';
import '../../l10n/generated/app_localizations.dart';

/// One FAQ entry: a topic title, a short grounded answer, and its icon.
typedef HelpEntry = ({String title, String body, IconData icon});

/// Offline help center: short answers to the questions that come up most.
///
/// Everything is static and answered from the app's own behavior - no links
/// out and nothing is fetched, so it works the same with no network.
class HelpSheet extends StatelessWidget {
  const HelpSheet({super.key});

  /// The FAQ, resolved from the active locale. Kept as data so tests can
  /// assert every topic is present.
  static List<HelpEntry> entries(AppLocalizations l10n) => [
    (
      title: l10n.helpCheckInTitle,
      body: l10n.helpCheckInBody,
      icon: M3EIcons.check_circle,
    ),
    (
      title: l10n.helpFreezesTitle,
      body: l10n.helpFreezesBody,
      icon: M3EIcons.ac_unit,
    ),
    (
      title: l10n.helpVacationTitle,
      body: l10n.helpVacationBody,
      icon: M3EIcons.beach_access,
    ),
    (title: l10n.helpSyncTitle, body: l10n.helpSyncBody, icon: M3EIcons.sync),
    (
      title: l10n.helpBackupTitle,
      body: l10n.helpBackupBody,
      icon: M3EIcons.backup,
    ),
    (
      title: l10n.helpWidgetsTitle,
      body: l10n.helpWidgetsBody,
      icon: M3EIcons.widgets,
    ),
    (
      title: l10n.helpAutomationTitle,
      body: l10n.helpAutomationBody,
      icon: M3EIcons.settings_remote,
    ),
  ];

  /// Opens the help sheet.
  static Future<void> show(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return M3EBottomSheet.showAdaptive<void>(
      context,
      title: l10n.helpTitle,
      initialValue: M3EBottomSheetValue.expanded,
      builder: (_) => const HelpSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = M3ETheme.of(context);
    final entries = HelpSheet.entries(l10n);
    // showAdaptive already titles the side sheet on wide windows; on compact
    // the bottom sheet has no header, so the body carries the title itself.
    final wide = isWideSheet(context);

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        if (!wide) ...[
          Text(
            l10n.helpTitle,
            style: theme.typography.emphasized.headlineSmall,
          ),
          const SizedBox(height: 4),
          Text(
            l10n.helpSubtitle,
            style: theme.typography.baseline.bodyMedium.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
        ],
        for (var i = 0; i < entries.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: SpringEntrance(
              index: i,
              rise: 12,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        entries[i].icon,
                        size: 20,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          entries[i].title,
                          style: theme.typography.emphasized.titleSmall,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    entries[i].body,
                    style: theme.typography.baseline.bodyMedium.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: M3EButton(
            key: const ValueKey('help-done'),
            style: M3EButtonStyle.text,
            onPressed: () => Navigator.of(context).pop(),
            label: Text(l10n.done),
          ),
        ),
      ],
    );
  }
}
