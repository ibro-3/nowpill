import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/layout/content_pane.dart';
import '../../core/router/app_router.dart';
import '../../l10n/generated/app_localizations.dart';

/// Branded replacement for go_router's default error page.
///
/// Deep links can contain stale or invalid ids; this screen keeps the user in
/// the app and offers one clear way back instead of a developer-facing error.
class NotFoundScreen extends StatelessWidget {
  const NotFoundScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: M3EAppBar.top(titleText: l10n.notFoundTitle),
      body: AppContentPane(
        maxWidth: 640,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  M3EIcons.explore_off_outlined,
                  size: 48,
                  color: M3ETheme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 16),
                Text(
                  l10n.notFoundTitle,
                  style: M3ETheme.of(context).typography.baseline.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.notFoundBody,
                  style: M3ETheme.of(context).typography.baseline.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                M3EButton.filled(
                  label: Text(l10n.goToToday),
                  onPressed: () => context.go(AppRoutes.today),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
