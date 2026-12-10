import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

/// An icon-only action with a full 48x48dp target.
///
/// M3E paints a 40dp icon-button face and leaves the gesture on that face even
/// though M3 requires a 48x48dp minimum target. This widget fills an explicit
/// 48dp box ([M3EIconButton.matchParentConstraints]) so the whole slot is
/// tappable, and [MergeSemantics] folds the tooltip label onto the tappable
/// node so screen readers announce the action instead of an unnamed button.
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.variant = M3EIconButtonVariant.standard,
    this.size = M3EIconButtonSize.sm,
    this.semanticLabel,
    this.isSelected,
    this.selectedIcon,
    this.focusNode,
    super.key,
  });

  /// The icon painted in the button.
  final Widget icon;

  /// Accessible name of the action (also shown as a tooltip).
  final String tooltip;

  /// Extra semantics label; defaults to [tooltip] inside M3E.
  final String? semanticLabel;

  final VoidCallback? onPressed;
  final M3EIconButtonVariant variant;
  final M3EIconButtonSize size;
  final bool? isSelected;
  final Widget? selectedIcon;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: SizedBox(
        width: 48,
        height: 48,
        child: M3EIconButton(
          variant: variant,
          size: size,
          matchParentConstraints: true,
          icon: icon,
          selectedIcon: selectedIcon,
          isSelected: isSelected,
          tooltip: tooltip,
          semanticLabel: semanticLabel,
          focusNode: focusNode,
          onPressed: onPressed,
        ),
      ),
    );
  }
}
