import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/theme/app_surfaces.dart';
import '../../../domain/date_utils.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../stats_providers.dart';

/// A static, locally rendered summary card for the current year: check-in
/// count, best streak, habit count, and an active-days year grid. Contains
/// no tickers or springs, so a `RepaintBoundary` capture is exact.
class YearShareCard extends StatelessWidget {
  const YearShareCard({required this.data, super.key});

  final YearShareData data;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.clamp(0.0, 360.0);
        return Container(
          width: width,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(AppShape.heroIncreased),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  M3EShapeContainer(
                    kind: M3EShapeKind.softBurst,
                    width: 36,
                    height: 36,
                    color: scheme.primary,
                    child: Icon(
                      M3EIcons.auto_awesome,
                      size: 18,
                      color: scheme.onPrimary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'NowPill',
                    style: theme.typography.emphasized.titleMedium.copyWith(
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                '${data.year}',
                style: theme.typography.emphasized.headlineLarge.copyWith(
                  color: scheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _figure(theme, '${data.checkins}', l10n.shareYearCheckins),
                  _figure(
                    theme,
                    '${data.bestStreak}',
                    l10n.shareYearBestStreak,
                  ),
                  _figure(theme, '${data.habits}', l10n.shareYearHabits),
                ],
              ),
              const SizedBox(height: 20),
              ExcludeSemantics(child: _YearGrid(data: data)),
            ],
          ),
        );
      },
    );
  }

  Widget _figure(M3EThemeData theme, String value, String label) {
    final scheme = theme.colorScheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: theme.typography.emphasized.headlineSmall.copyWith(
              color: scheme.onPrimaryContainer,
            ),
          ),
          Text(
            label,
            style: theme.typography.baseline.labelMedium.copyWith(
              color: scheme.onPrimaryContainer,
            ),
          ),
        ],
      ),
    );
  }
}

/// 53×7 active-days grid for the card's year (Monday-start rows).
class _YearGrid extends StatelessWidget {
  const _YearGrid({required this.data});

  final YearShareData data;

  @override
  Widget build(BuildContext context) {
    final scheme = M3ETheme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        const cols = 53;
        const gap = 2.0;
        final cell = (constraints.maxWidth - (cols - 1) * gap) / cols;
        final jan1 = DateTime(data.year);
        final active = <(int, int)>{
          for (final key in data.activeDays) _cellFor(jan1, parseDate(key)),
        };
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var row = 0; row < 7; row++) ...[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var col = 0; col < cols; col++) ...[
                    Container(
                      width: cell,
                      height: cell,
                      decoration: BoxDecoration(
                        color: active.contains((col, row))
                            ? scheme.primary
                            : scheme.surfaceContainerHighest.withValues(
                                alpha: 0.55,
                              ),
                        borderRadius: BorderRadius.circular(AppShape.xsmall),
                      ),
                    ),
                    if (col < cols - 1) const SizedBox(width: gap),
                  ],
                ],
              ),
              if (row < 6) const SizedBox(height: gap),
            ],
          ],
        );
      },
    );
  }

  (int, int) _cellFor(DateTime jan1, DateTime day) {
    var week = daysBetween(jan1, day) ~/ 7;
    if (week > 52) week = 52;
    if (week < 0) week = 0;
    return (week, day.weekday - 1);
  }
}

/// Preview dialog with the card and its Share action (PNG via
/// `RepaintBoundary`, shared through the platform share sheet).
Future<void> showYearShareDialog(BuildContext context) {
  return M3EDialog.show<void>(context, dialog: const _YearShareDialog());
}

class _YearShareDialog extends ConsumerStatefulWidget {
  const _YearShareDialog();

  @override
  ConsumerState<_YearShareDialog> createState() => _YearShareDialogState();
}

class _YearShareDialogState extends ConsumerState<_YearShareDialog> {
  final _boundaryKey = GlobalKey();
  bool _sharing = false;

  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      final boundary =
          _boundaryKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 3);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData?.buffer.asUint8List();
      if (bytes == null || !mounted) return;
      final year = ref.read(yearShareDataProvider).year;
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes,
              mimeType: 'image/png',
              name: 'nowpill-$year.png',
            ),
          ],
          subject: AppLocalizations.of(context).shareYearSubject,
        ),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final data = ref.watch(yearShareDataProvider);
    return M3EDialog(
      title: l10n.shareYearCard,
      content: RepaintBoundary(
        key: _boundaryKey,
        child: YearShareCard(data: data),
      ),
      actions: [
        M3EButton(
          style: M3EButtonStyle.text,
          onPressed: () => Navigator.of(context).pop(),
          label: Text(l10n.cancel),
        ),
        M3EButton(
          key: const ValueKey('year-share-confirm'),
          onPressed: _sharing ? null : _share,
          label: Text(l10n.shareYearCard),
        ),
      ],
    );
  }
}
