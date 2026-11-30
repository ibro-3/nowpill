import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import '../theme/app_surfaces.dart' show AppShape;

/// Adds an M3 focus ring and Enter/Space activation to a card.
///
/// Pointer gestures stay on the card itself; this wrapper only contributes
/// keyboard behaviour, so it does not duplicate tap handling for touch users.
class AppFocusableCard extends StatefulWidget {
  const AppFocusableCard({
    required this.child,
    this.onActivate,
    this.autofocus = false,
    super.key,
  });

  final Widget child;
  final VoidCallback? onActivate;

  /// Only for a single initial focus target; feeds leave this false.
  final bool autofocus;

  @override
  State<AppFocusableCard> createState() => _AppFocusableCardState();
}

class _AppFocusableCardState extends State<AppFocusableCard> {
  final FocusNode _node = FocusNode();

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || widget.onActivate == null) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.space) {
      widget.onActivate!();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _node,
      autofocus: widget.autofocus,
      onKeyEvent: _onKey,
      child: M3EFocusRing(
        radius: BorderRadius.circular(AppShape.card),
        focused: _node.hasFocus,
        child: widget.child,
      ),
    );
  }
}
