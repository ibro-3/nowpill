import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/device_lock.dart';
import '../../core/platform/screen_privacy.dart';
import '../../core/settings/app_settings_provider.dart';
import '../../l10n/generated/app_localizations.dart';
import '../lock/lock_gate.dart';

/// App lock and screenshot privacy controls. Both are independent preferences;
/// neither touches the backup format or sync payload.
class PrivacyCard extends ConsumerWidget {
  const PrivacyCard({required this.theme, super.key});

  final M3EThemeData theme;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(currentSettingsProvider);
    final notifier = ref.read(appSettingsProvider.notifier);
    final availability = ref.watch(deviceLockAvailabilityProvider).value;
    final canLock = availability == DeviceLockAvailability.available;
    final lockSubtitle = switch (availability) {
      DeviceLockAvailability.noDeviceLock => l10n.privacyLockUnavailable,
      DeviceLockAvailability.unsupported => l10n.privacyLockUnsupported,
      _ => l10n.privacyLockDesc,
    };
    final nativeBlocking = isScreenCaptureBlockingSupported;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.privacyLock, style: theme.typography.baseline.titleMedium),
        const SizedBox(height: 4),
        Text(
          lockSubtitle,
          style: theme.typography.baseline.bodySmall.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        _PrivacySwitchRow(
          theme: theme,
          title: l10n.privacyLock,
          subtitle: lockSubtitle,
          value: settings.appLockEnabled,
          onChanged: canLock ? notifier.setAppLockEnabled : null,
        ),
        if (settings.appLockEnabled) ...[
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: M3EButton.icon(
              key: const ValueKey('lock-now-button'),
              style: M3EButtonStyle.outlined,
              icon: const Icon(M3EIcons.lock),
              label: Text(l10n.privacyLockNow),
              onPressed: () => ref.read(lockRequestProvider.notifier).request(),
            ),
          ),
        ],
        const SizedBox(height: 20),
        Text(
          l10n.privacyScreenshots,
          style: theme.typography.baseline.titleMedium,
        ),
        const SizedBox(height: 4),
        Text(
          nativeBlocking
              ? l10n.privacyScreenshotsDesc
              : l10n.privacyScreenshotsUnsupported,
          style: theme.typography.baseline.bodySmall.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        _PrivacySwitchRow(
          theme: theme,
          title: l10n.privacyScreenshots,
          subtitle: nativeBlocking
              ? l10n.privacyScreenshotsDesc
              : l10n.privacyScreenshotsUnsupported,
          value: settings.screenshotPrivacy,
          onChanged: notifier.setScreenshotPrivacy,
        ),
        if (kIsWeb || defaultTargetPlatform == TargetPlatform.linux) ...[
          const SizedBox(height: 8),
          Text(
            l10n.privacyScreenshotsUnsupported,
            style: theme.typography.baseline.bodySmall.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

/// Same shape as Settings' other switch rows, but supports a disabled state for
/// platforms without device auth.
class _PrivacySwitchRow extends StatelessWidget {
  const _PrivacySwitchRow({
    required this.theme,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final M3EThemeData theme;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.typography.baseline.titleMedium),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: theme.typography.baseline.bodySmall.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Semantics(
          label: title,
          child: M3ESwitch(value: value, onChanged: onChanged),
        ),
      ],
    );
  }
}
