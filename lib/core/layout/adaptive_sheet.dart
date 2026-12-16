import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

/// Whether an adaptive bottom sheet renders as a side sheet at this width.
///
/// The three sheet bodies that title themselves on compact layouts used to
/// repeat this check with the same comment.
bool isWideSheet(BuildContext context) {
  final theme = M3ETheme.of(context);
  return MediaQuery.sizeOf(context).width >=
      theme.bottomSheetTheme.adaptiveSideSheetBreakpoint;
}
