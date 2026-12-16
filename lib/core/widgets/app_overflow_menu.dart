import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import 'app_icon_button.dart';

/// One entry of an [AppBarOverflowMenu].
class AppOverflowItem {
  const AppOverflowItem({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
}

/// App-bar overflow ("more") action: one icon button that opens a menu.
///
/// M3 app bars carry one or two essential actions; everything else belongs
/// here. Uses a [MenuAnchor] like the existing sort menu (swapping to the M3E
/// menu component is a separate task).
class AppBarOverflowMenu extends StatelessWidget {
  const AppBarOverflowMenu({required this.items, super.key});

  final List<AppOverflowItem> items;

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      menuChildren: [
        for (final item in items)
          MenuItemButton(
            leadingIcon: Icon(item.icon),
            onPressed: item.onPressed,
            child: Text(item.label),
          ),
      ],
      builder: (context, controller, child) => AppIconButton(
        icon: const Icon(M3EIcons.more_vert),
        tooltip: MaterialLocalizations.of(context).showMenuTooltip,
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}
