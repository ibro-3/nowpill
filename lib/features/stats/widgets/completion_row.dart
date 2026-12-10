import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/app_format.dart';
import '../../../core/motion/motion_scheme_provider.dart';
import '../../../core/theme/app_surfaces.dart';
import '../../../core/widgets/spring_draw_on.dart';

/// One ranked completion row: icon, label, detail, percentage, and bar.
///
/// The bar fills from the baseline with the shared draw-on spring (the same
/// primitive as the stats charts) instead of a second, nested spring: the row
/// content is hoisted out of the per-tick rebuild and only the bar is redrawn.
class CompletionRow extends StatelessWidget {
  const CompletionRow({
    required this.label,
    required this.percent,
    required this.color,
    this.detail,
    this.icon,
    this.onTap,
    super.key,
  });

  final String label;
  final String? detail;
  final int percent;
  final Color color;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final scheme = theme.colorScheme;
    final percentLabel = AppFormat.percent(
      percent,
      Localizations.localeOf(context).toLanguageTag(),
    );

    final row = Row(
      children: [
        M3EShapeContainer(
          kind: M3EShapeKind.cookie6Sided,
          width: 36,
          height: 36,
          color: color.withValues(alpha: 0.18),
          child: Icon(
            icon ?? M3EIcons.groups,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.baseline.titleSmall.copyWith(
                  color: scheme.onSurface,
                ),
              ),
              if (detail != null)
                Text(
                  detail!,
                  style: theme.typography.baseline.labelSmall.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          percentLabel,
          style: theme.typography.emphasized.titleSmall.copyWith(
            color: scheme.onSurface,
          ),
        ),
      ],
    );

    final content = onTap != null
        ? InkWell(
            onTap: onTap,
            // Optical roundness: the child of a 12dp card must not reuse
            // the parent's radius (inner = outer - padding).
            borderRadius: BorderRadius.circular(
              AppShape.inner(AppShape.card, 4),
            ),
            // M3 lists need a 48dp-high target; the row's 36dp icon does
            // not reach it on its own.
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: row,
            ),
          )
        : row;

    return Semantics(
      container: true,
      label: '$label $percentLabel',
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: SpringDrawOn(
          child: content,
          progressBuilder: (context, progress, child) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              child,
              const SizedBox(height: 6),
              _bar(context, progress),
            ],
          ),
        ),
      ),
    );
  }

  /// The bar at [progress] of its final fill.
  Widget _bar(BuildContext context, double progress) {
    final scheme = M3ETheme.of(context).colorScheme;
    final reduced = MotionScope.of(context).reduced;
    final value = (percent / 100) * progress.clamp(0.0, 1.0);
    final label = AppFormat.percent(
      percent,
      Localizations.localeOf(context).toLanguageTag(),
    );
    // M3: the active indicator uses the primary role so it clears
    // 3:1 on the track. Per-entity color stays in the icon wash.
    // The wavy variant has its own ambient wave ticker, so reduced motion
    // renders the flat shape instead.
    return reduced
        ? M3EProgressIndicator.linear(
            value: value,
            color: scheme.primary,
            semanticsLabel: label,
          )
        : M3EProgressIndicator.linearWavy(
            value: value,
            color: scheme.primary,
            semanticsLabel: label,
          );
  }
}
