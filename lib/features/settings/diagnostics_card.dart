import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/platform/error_log.dart';
import '../../l10n/generated/app_localizations.dart';

/// Settings → Diagnostics: shows how many uncaught errors this session kept
/// in memory and lets the user export or clear them.
///
/// The export reuses the app's existing share-sheet path
/// (`SharePlus.instance.share`), so diagnostics leave the device only when the
/// user picks a destination. Nothing is uploaded automatically.
class DiagnosticsCard extends StatefulWidget {
  const DiagnosticsCard({required this.theme, this.log, super.key});

  final M3EThemeData theme;

  /// Test seam; defaults to the process-wide log the error handlers write to.
  final ErrorLog? log;

  @override
  State<DiagnosticsCard> createState() => _DiagnosticsCardState();
}

class _DiagnosticsCardState extends State<DiagnosticsCard> {
  bool _sharing = false;

  ErrorLog get _log => widget.log ?? ErrorLog.instance;

  Future<void> _export() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    final l10n = AppLocalizations.of(context);
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: _log.exportText(),
          subject: l10n.diagnosticsExportSubject,
        ),
      );
    } catch (_) {
      if (mounted) {
        M3ESnackbar.show(context, message: l10n.diagnosticsShareFailed);
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  void _clear() {
    _log.clear();
    setState(() {});
    M3ESnackbar.show(
      context,
      message: AppLocalizations.of(context).diagnosticsCleared,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = widget.theme;
    final entries = _log.entries;
    final hasEntries = entries.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.diagnosticsTitle,
          style: theme.typography.baseline.titleMedium,
        ),
        const SizedBox(height: 4),
        Text(
          l10n.diagnosticsDesc,
          style: theme.typography.baseline.bodySmall.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          hasEntries
              ? l10n.diagnosticsEntries(entries.length)
              : l10n.diagnosticsEmpty,
          key: const ValueKey('diagnostics-count'),
          style: theme.typography.baseline.bodyMedium.copyWith(
            color: hasEntries
                ? theme.colorScheme.error
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            M3EButton.icon(
              key: const ValueKey('diagnostics-export'),
              onPressed: hasEntries && !_sharing ? _export : null,
              style: M3EButtonStyle.tonal,
              icon: const Icon(M3EIcons.share),
              label: Text(l10n.diagnosticsExport),
            ),
            M3EButton.icon(
              key: const ValueKey('diagnostics-clear'),
              onPressed: hasEntries ? _clear : null,
              style: M3EButtonStyle.outlined,
              icon: const Icon(M3EIcons.delete_outline),
              label: Text(l10n.diagnosticsClear),
            ),
          ],
        ),
      ],
    );
  }
}
