import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../router/app_router.dart';

class _OpenSearchIntent extends Intent {
  const _OpenSearchIntent();
}

class _GoTodayIntent extends Intent {
  const _GoTodayIntent();
}

class _GoTabIntent extends Intent {
  const _GoTabIntent(this.location);

  final String location;
}

class _ShowHelpIntent extends Intent {
  const _ShowHelpIntent();
}

/// Ctrl/Cmd+1…5 select the five primary destinations without leaving the
/// shell. Modified digits cannot collide with text entry.
const _tabRoutes = <String>[
  AppRoutes.today,
  AppRoutes.tasks,
  AppRoutes.habits,
  AppRoutes.stats,
  AppRoutes.chat,
];

const _digitKeys = <LogicalKeyboardKey>[
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
];

/// Desktop-style shortcuts layered around the app.
///
/// Only combinations that cannot collide with text entry are used. M3
/// expects apps to support physical keyboards as well as touch and pointer.
class AppKeyboardShortcuts extends StatefulWidget {
  const AppKeyboardShortcuts({
    required this.router,
    required this.child,
    super.key,
  });

  /// The router is passed in explicitly: this widget sits in
  /// `MaterialApp.builder`, above the scope `context.go()` looks up.
  final GoRouter router;
  final Widget child;

  @override
  State<AppKeyboardShortcuts> createState() => _AppKeyboardShortcutsState();
}

class _AppKeyboardShortcutsState extends State<AppKeyboardShortcuts> {
  /// True between a `g` keypress and the next key, used for two-key jumps
  /// (`g t`, `g h`, …) without reserving bare letters globally.
  bool _goPending = false;

  static String? _goRoute(LogicalKeyboardKey key) => switch (key) {
    LogicalKeyboardKey.keyD => AppRoutes.today,
    LogicalKeyboardKey.keyT => AppRoutes.tasks,
    LogicalKeyboardKey.keyH => AppRoutes.habits,
    LogicalKeyboardKey.keyS => AppRoutes.stats,
    LogicalKeyboardKey.keyC => AppRoutes.chat,
    _ => null,
  };

  bool get _editingText {
    final focus = FocusManager.instance.primaryFocus;
    return focus?.context?.findAncestorWidgetOfExactType<EditableText>() !=
        null;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || _editingText) return KeyEventResult.ignored;

    if (event.logicalKey == LogicalKeyboardKey.keyG) {
      _goPending = true;
      return KeyEventResult.handled;
    }
    if (_goPending) {
      _goPending = false;
      final route = _goRoute(event.logicalKey);
      if (route != null) {
        widget.router.go(route);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  void _showHelp() {
    // `context` here is above the Navigator; use the root navigator key.
    final context = appNavigatorKey.currentContext;
    if (context == null) return;
    final l10n = AppLocalizations.of(context);
    M3EDialog.show<void>(
      context,
      dialog: M3EDialog(
        title: l10n.shortcutsTitle,
        // The dialog scrolls its content, so the shortcut list can grow
        // without clipping at large text sizes.
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.shortcutsIntro),
            const SizedBox(height: 16),
            Text(l10n.shortcutsTabs),
            const SizedBox(height: 8),
            Text(l10n.shortcutsSearch),
            const SizedBox(height: 8),
            Text(l10n.shortcutsGo),
            const SizedBox(height: 8),
            Text(l10n.shortcutsToday),
            const SizedBox(height: 8),
            Text(l10n.shortcutsHelp),
          ],
        ),
        actions: [
          M3EButton(
            style: M3EButtonStyle.text,
            onPressed: () => Navigator.of(context).pop(),
            label: Text(l10n.shortcutsClose),
          ),
        ],
      ),
    );
  }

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
        LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.slash):
            const _ShowHelpIntent(),
        LogicalKeySet(LogicalKeyboardKey.meta, LogicalKeyboardKey.slash):
            const _ShowHelpIntent(),
        for (var i = 0; i < _tabRoutes.length; i++) ...{
          LogicalKeySet(LogicalKeyboardKey.control, _digitKeys[i]):
              _GoTabIntent(_tabRoutes[i]),
          LogicalKeySet(LogicalKeyboardKey.meta, _digitKeys[i]): _GoTabIntent(
            _tabRoutes[i],
          ),
        },
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _OpenSearchIntent: CallbackAction<_OpenSearchIntent>(
            onInvoke: (_) {
              widget.router.go(AppRoutes.search);
              return null;
            },
          ),
          _GoTodayIntent: CallbackAction<_GoTodayIntent>(
            onInvoke: (_) {
              widget.router.go(AppRoutes.today);
              return null;
            },
          ),
          _GoTabIntent: CallbackAction<_GoTabIntent>(
            onInvoke: (intent) {
              widget.router.go(intent.location);
              return null;
            },
          ),
          _ShowHelpIntent: CallbackAction<_ShowHelpIntent>(
            onInvoke: (_) {
              _showHelp();
              return null;
            },
          ),
        },
        child: Focus(onKeyEvent: _onKey, child: widget.child),
      ),
    );
  }
}
