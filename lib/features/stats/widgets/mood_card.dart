import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_surfaces.dart';
import '../../../core/widgets/analytics_card.dart';
import '../../../domain/insights_engine.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../stats_providers.dart';

/// How completion splits across mood bands, with a compact weekly mood trend.
///
/// Mood is only recorded on check-in days, so the caption makes clear the
/// rates describe those days and say nothing about unchecked ones.
class MoodCard extends ConsumerWidget {
  const MoodCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = M3ETheme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final insight = ref.watch(moodInsightProvider);
    final bucketLabels = [
      l10n.statsMoodLow,
      l10n.statsMoodMid,
      l10n.statsMoodHigh,
    ];

    return AnalyticsCard(
      title: l10n.statsMood,
      icon: M3EIcons.mood,
      footer: Text(
        l10n.statsMoodCaption,
        style: theme.typography.baseline.labelSmall.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      child: !insight.hasEnoughData
          ? Text(
              l10n.statsMoodNotEnough,
              style: theme.typography.baseline.bodySmall.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (insight.trend.isNotEmpty) ...[
                  _MoodTrend(trend: insight.trend),
                  const SizedBox(height: 12),
                ],
                Text(
                  l10n.statsMoodDays(insight.days),
                  style: theme.typography.baseline.labelMedium.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < insight.buckets.length; i++) ...[
                  _MoodBucketRow(
                    label: bucketLabels[i],
                    bucket: insight.buckets[i],
                  ),
                  if (i < insight.buckets.length - 1) const SizedBox(height: 8),
                ],
              ],
            ),
    );
  }
}

/// A compact sparkline of the mean mood per ISO week, oldest first, with the
/// latest week highlighted. Purely visual: the bucket rows carry the data.
class _MoodTrend extends StatelessWidget {
  const _MoodTrend({required this.trend});

  final List<({String weekStart, double average})> trend;

  static const double _height = 32;
  static const double _minBar = 6;
  static const double _maxBarWidth = 8;
  static const double _maxGap = 4;

  @override
  Widget build(BuildContext context) {
    final scheme = M3ETheme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SizedBox(
        key: const ValueKey('mood-trend'),
        height: _height,
        // The bar count grows with the stats range (a year is ~53 weeks), so
        // the slot width is derived from the card width instead of a fixed
        // 8dp bar + 4dp gap that overflows on a 320dp phone.
        child: LayoutBuilder(
          builder: (context, constraints) {
            final slot = constraints.maxWidth / trend.length;
            final gap = slot >= _maxBarWidth + _maxGap ? _maxGap : slot * 0.4;
            final barWidth = (slot - gap).clamp(1.0, _maxBarWidth);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < trend.length; i++)
                  Container(
                    width: barWidth,
                    height:
                        _minBar + trend[i].average / 5 * (_height - _minBar),
                    margin: EdgeInsetsDirectional.only(
                      end: i == trend.length - 1 ? 0 : gap,
                    ),
                    decoration: BoxDecoration(
                      color: i == trend.length - 1
                          ? scheme.primary
                          : scheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(AppShape.xsmall),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// One mood band: its label, a completion bar, and the rate as a percentage.
/// Bands without due days keep a dash instead of claiming a rate.
class _MoodBucketRow extends StatelessWidget {
  const _MoodBucketRow({required this.label, required this.bucket});

  final String label;
  final MoodBucketStat bucket;

  static const double _barHeight = 8;
  static const double _valueWidth = 40;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final scheme = theme.colorScheme;
    final rate = bucket.rate;
    final percent = rate == null ? null : (rate * 100).round();
    final value = percent == null ? '–' : '$percent%';
    // Check-ins can land on unscheduled days, so done can exceed due and the
    // rate can pass 1. The percentage stays honest; the fill bar cannot grow
    // past its track.
    final fill = (rate ?? 0).clamp(0.0, 1.0).toDouble();

    return Semantics(
      // Its own node so a screen reader can move band by band instead of
      // hearing the whole card as one long label.
      container: true,
      label: percent == null
          ? label
          : '$label: $percent% (${bucket.done}/${bucket.due})',
      excludeSemantics: true,
      child: Row(
        children: [
          SizedBox(
            width: 104,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.baseline.labelMedium.copyWith(
                color: scheme.onSurface,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => Stack(
                children: [
                  Container(
                    key: ValueKey('mood-band-track-${bucket.minMood}'),
                    height: _barHeight,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(AppShape.xsmall),
                    ),
                  ),
                  Container(
                    key: ValueKey('mood-band-fill-${bucket.minMood}'),
                    height: _barHeight,
                    width: constraints.maxWidth * fill,
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      borderRadius: BorderRadius.circular(AppShape.xsmall),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: _valueWidth,
            child: Text(
              value,
              maxLines: 1,
              textAlign: TextAlign.end,
              style: theme.typography.baseline.labelMedium.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
