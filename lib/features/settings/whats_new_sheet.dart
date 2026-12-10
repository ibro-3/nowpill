import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/motion/spring_entrance.dart';
import '../../l10n/generated/app_localizations.dart';

/// Shared-preferences key holding the last app version whose What's new sheet
/// was shown.
///
/// Deliberately outside the `AppSettings` JSON: it is a per-device marker, not
/// a user preference, and it must never sync between devices (each device
/// updates on its own schedule).
const String kWhatsNewSeenVersionKey = 'whatsNewSeenVersion';

/// Whether Settings may open What's new on its own.
///
/// Version discovery goes through package_info_plus, whose platform I/O never
/// completes under the widget-test fake clock. Under the flutter_test binding
/// this is off by default; the sheet's own tests override it to true and mock
/// the version. Real app runs always get `true`.
final whatsNewAutoShowProvider = Provider<bool>((ref) {
  return !WidgetsBinding.instance.runtimeType.toString().endsWith(
    'TestWidgetsFlutterBinding',
  );
});

/// A short, one-time "what's new" tour after an update.
///
/// [maybeShow] announces each app version at most once. The content is a
/// handful of highlights, not a changelog: it is meant to be read in a few
/// seconds and dismissed.
class WhatsNewSheet extends StatelessWidget {
  const WhatsNewSheet({super.key});

  /// Opens the sheet when this app version has not been announced yet.
  ///
  /// Reads the running version from package_info_plus (the same source as the
  /// About card) and remembers it in shared preferences. The version is
  /// marked seen before the sheet opens, so dismissing it still counts as
  /// seen. Silently does nothing when the version cannot be read (e.g. a bare
  /// widget test) or is empty.
  static Future<void> maybeShow(BuildContext context) async {
    final String version;
    try {
      version = (await PackageInfo.fromPlatform()).version;
    } catch (_) {
      // Method channel unavailable (tests/web without a mock): stay quiet.
      return;
    }
    if (version.isEmpty) return;

    final SharedPreferences prefs;
    try {
      prefs = await SharedPreferences.getInstance();
    } catch (_) {
      return;
    }
    if (prefs.getString(kWhatsNewSeenVersionKey) == version) return;
    if (!context.mounted) return;
    await prefs.setString(kWhatsNewSeenVersionKey, version);
    if (!context.mounted) return;
    await show(context);
  }

  /// Opens the sheet unconditionally (the About entry).
  static Future<void> show(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return M3EBottomSheet.showAdaptive<void>(
      context,
      title: l10n.whatsNewTitle,
      initialValue: M3EBottomSheetValue.expanded,
      builder: (_) => const WhatsNewSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = M3ETheme.of(context);
    final highlights = <(IconData, String)>[
      (M3EIcons.auto_awesome, l10n.whatsNewSoul),
      (M3EIcons.nights_stay, l10n.whatsNewWrapUp),
      (M3EIcons.celebration, l10n.whatsNewCeremony),
      (M3EIcons.animation, l10n.whatsNewMotion),
      (M3EIcons.translate, l10n.whatsNewTranslations),
    ];
    // showAdaptive already titles the side sheet on wide windows; on compact
    // the bottom sheet has no header, so the body carries the title itself.
    final wide =
        MediaQuery.sizeOf(context).width >=
        theme.bottomSheetTheme.adaptiveSideSheetBreakpoint;

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        if (!wide) ...[
          Text(
            l10n.whatsNewTitle,
            style: theme.typography.emphasized.headlineSmall,
          ),
          const SizedBox(height: 16),
        ],
        for (var i = 0; i < highlights.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: SpringEntrance(
              index: i,
              rise: 12,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    highlights[i].$1,
                    size: 22,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      highlights[i].$2,
                      style: theme.typography.baseline.bodyLarge,
                    ),
                  ),
                ],
              ),
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: M3EButton(
            key: const ValueKey('whats-new-done'),
            style: M3EButtonStyle.text,
            onPressed: () => Navigator.of(context).pop(),
            label: Text(l10n.done),
          ),
        ),
      ],
    );
  }
}
