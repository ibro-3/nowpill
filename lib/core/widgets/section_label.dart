import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

/// Small label above a group of editor fields.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, this.theme, {super.key});

  final String text;
  final M3EThemeData theme;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: theme.typography.emphasized.titleSmall.copyWith(
      color: theme.colorScheme.primary,
    ),
  );
}
