import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

/// Best-effort privacy for platforms without an OS-level screen-capture block
/// (desktop and web). The app stays mounted underneath; an opaque cover is
/// layered over it whenever the window loses visibility so app switchers and
/// desktop previews never show live habit/task content.
class PrivacyShield extends StatefulWidget {
  const PrivacyShield({required this.child, super.key});

  final Widget child;

  @override
  State<PrivacyShield> createState() => _PrivacyShieldState();
}

class _PrivacyShieldState extends State<PrivacyShield>
    with WidgetsBindingObserver {
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final covered = switch (state) {
      AppLifecycleState.paused || AppLifecycleState.hidden => true,
      AppLifecycleState.resumed => false,
      AppLifecycleState.inactive || AppLifecycleState.detached => _covered,
    };
    if (covered != _covered && mounted) setState(() => _covered = covered);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        if (_covered)
          Positioned.fill(
            child: AbsorbPointer(
              // Opaque dark cover for app switchers / task changer; nothing
              // behind it shows while backgrounded. M3 scrim role, no invented
              // color.
              child: ColoredBox(
                color: M3ETheme.of(context).colorScheme.scrim
                    .withValues(alpha: 1.0),
              ),
            ),
          ),
      ],
    );
  }
}
