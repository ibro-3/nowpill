import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

/// One analytics concept per card: a header row (icon, title, optional
/// actions) and the chart or list it belongs to.
///
/// Shared by Stats, habit detail and Insights so every chart card speaks the
/// same grammar. The caller owns the content's padding and semantics.
class AnalyticsCard extends StatelessWidget {
  const AnalyticsCard({
    required this.title,
    required this.icon,
    required this.child,
    this.header,
    this.footer,
    super.key,
  });

  final String title;
  final IconData icon;

  /// Trailing controls in the header row (arrows, expand, overflow).
  final Widget? header;
  final Widget child;

  /// Optional trailing line under the content (a link or caption).
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    return M3ECard(
      variant: M3ECardVariant.filled,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.emphasized.titleMedium.copyWith(
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
              if (header != null) ?header,
            ],
          ),
          const SizedBox(height: 16),
          child,
          if (footer != null) ...[const SizedBox(height: 12), footer!],
        ],
      ),
    );
  }
}
