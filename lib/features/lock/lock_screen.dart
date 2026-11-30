import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/device_lock.dart';
import '../../core/widgets/splash_logo.dart';
import '../../l10n/generated/app_localizations.dart';

/// Full-screen gate shown instead of the app while the gate is locked.
///
/// The routed app is not merely covered — it is not built at all — so no
/// habit, task or note content renders behind the unlock prompt or appears in
/// the Android recents snapshot.
class LockScreen extends StatelessWidget {
  const LockScreen({
    required this.result,
    required this.busy,
    required this.onUnlock,
    super.key,
  });

  final DeviceLockResult? result;
  final bool busy;
  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = M3ETheme.of(context);
    final message = switch (result) {
      DeviceLockResult.cancelled => l10n.lockCancelled,
      DeviceLockResult.lockedOut => l10n.lockLockedOut,
      DeviceLockResult.unavailable => l10n.lockUnavailable,
      DeviceLockResult.failed => l10n.lockFailed,
      DeviceLockResult.success || null => null,
    };

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SplashLogo(),
                  const SizedBox(height: 32),
                  Text(
                    l10n.lockTitle,
                    textAlign: TextAlign.center,
                    style: theme.typography.emphasized.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.lockReason,
                    textAlign: TextAlign.center,
                    style: theme.typography.baseline.bodyMedium.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (message != null) ...[
                    const SizedBox(height: 24),
                    Text(
                      message,
                      key: const ValueKey('lock-error'),
                      textAlign: TextAlign.center,
                      style: theme.typography.baseline.bodySmall.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 32),
                  M3EButton.icon(
                    key: const ValueKey('unlock-button'),
                    onPressed: busy ? null : onUnlock,
                    icon: const Icon(M3EIcons.lock_open),
                    label: Text(l10n.lockUnlock),
                  ),
                  if (busy) ...[
                    const SizedBox(height: 16),
                    const Center(child: M3ELoadingIndicator()),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
