import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../router/app_router.dart';

class _OpenSearchIntent extends Intent {
  const _OpenSearchIntent();
}

class _GoTodayIntent extends Intent {
  const _GoTodayIntent();
}

/// Desktop-style shortcuts layered around the app.
///
/// Only combinations that cannot collide with text entry are used. M3
/// expects apps to support physical keyboards as well as touch and pointer.
class AppKeyboardShortcuts extends StatelessWidget {
  const AppKeyboardShortcuts({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: <ShortcutActivator, Intent>{
        LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyK):
            const _OpenSearchIntent(),
        LogicalKeySet(LogicalKeyboardKey.meta, LogicalKeyboardKey.keyK):
            const _OpenSearchIntent(),
        LogicalKeySet(LogicalKeyboardKey.alt, LogicalKeyboardKey.home):
            const _GoTodayIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _OpenSearchIntent: CallbackAction<_OpenSearchIntent>(
            onInvoke: (_) {
              context.go(AppRoutes.search);
              return null;
            },
          ),
          _GoTodayIntent: CallbackAction<_GoTodayIntent>(
            onInvoke: (_) {
              context.go(AppRoutes.today);
              return null;
            },
          ),
        },
        child: child,
      ),
    );
  }
}
