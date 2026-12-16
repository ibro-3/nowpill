import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

/// A filled settings card with the app's standard padding.
class SettingsCard extends StatelessWidget {
  const SettingsCard({required this.theme, required this.child, super.key});

  final M3EThemeData theme;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return M3ECard(
      variant: M3ECardVariant.filled,
      padding: const EdgeInsets.all(20),
      child: child,
    );
  }
}

/// A titled switch row. [onChanged] is nullable for switches that can be
/// locked (e.g. while a screen-capture policy applies).
class SettingsSwitchRow extends StatelessWidget {
  const SettingsSwitchRow({
    required this.theme,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    super.key,
  });

  final M3EThemeData theme;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.typography.baseline.titleMedium),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: theme.typography.baseline.bodySmall.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        // The package exposes no semanticsLabel; name the switch with its
        // adjacent title so screen readers announce what it controls.
        Semantics(
          label: title,
          child: M3ESwitch(value: value, onChanged: onChanged),
        ),
      ],
    );
  }
}
