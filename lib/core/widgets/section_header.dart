import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import '../theme/app_identity.dart';
import '../theme/app_surfaces.dart';

/// A pill-shaped section label with an optional trailing affordance.
///
/// The label chip is the signature NowPill motif: the chip's outline uses
/// [AppShape.pill] while an [M3EShapeContainer] crops the label into the
/// expressive silhouette from [AppIdentity.iconShape]. The shape is a label
/// crop only — never a backdrop for body text.
class SectionHeader extends StatelessWidget {
  const SectionHeader({required this.label, this.trailing, super.key});

  /// The section label shown inside the pill chip.
  final String label;

  /// Optional widget aligned to the end of the row (a count, filter or action).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      header: true,
      container: true,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Container(
              key: const Key('section-header-chip'),
              padding: const EdgeInsets.all(1),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppShape.pill),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: M3EShapeContainer(
                kind: AppIdentity.iconShape,
                color: scheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.emphasized.labelLarge.copyWith(
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (trailing case final trailing?) ...[
            const SizedBox(width: 8),
            trailing,
          ],
        ],
      ),
    );
  }
}
