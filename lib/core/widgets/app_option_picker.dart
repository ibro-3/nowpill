import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../motion/spring_switcher.dart';

/// One selection surface for a set of options, Grit/Agendula style: a
/// full-screen dialog with connected tonal rows.
///
/// Without [previewOf] a tap closes the dialog with the chosen option. With a
/// preview the dialog stays open, the preview follows every tap, and the value
/// is only returned from the Done action - so a user can compare choices
/// before committing. Dismissing (back, close) always returns null.
///
/// [summaryOf] adds a supporting line per option (the "richness ladder": plain
/// rows → summaries → live preview).
Future<T?> showAppOptionPicker<T>(
  BuildContext context, {
  required String title,
  required List<T> options,
  required T selected,
  required String Function(T option) labelOf,
  String Function(T option)? summaryOf,
  Widget Function(T option)? previewOf,
}) async {
  // Done has to confirm the latest tap even though it lives in the dialog
  // header, outside the body's state: the body writes each choice here.
  final selection = ValueNotifier<T>(selected);
  try {
    return await M3EDialog.showFullScreen<T>(
      context,
      title: title,
      body: _OptionPickerBody<T>(
        options: options,
        initial: selected,
        labelOf: labelOf,
        summaryOf: summaryOf,
        previewOf: previewOf,
        onSelected: (option) => selection.value = option,
      ),
      action: previewOf == null
          ? null
          : Builder(
              builder: (dialogContext) => M3EButton.text(
                onPressed: () =>
                    Navigator.of(dialogContext).pop(selection.value),
                child: Text(AppLocalizations.of(dialogContext).done),
              ),
            ),
    );
  } finally {
    selection.dispose();
  }
}

class _OptionPickerBody<T> extends StatefulWidget {
  const _OptionPickerBody({
    required this.options,
    required this.initial,
    required this.labelOf,
    required this.onSelected,
    this.summaryOf,
    this.previewOf,
  });

  final List<T> options;
  final T initial;
  final String Function(T option) labelOf;
  final String Function(T option)? summaryOf;
  final Widget Function(T option)? previewOf;
  final ValueChanged<T> onSelected;

  @override
  State<_OptionPickerBody<T>> createState() => _OptionPickerBodyState<T>();
}

class _OptionPickerBodyState<T> extends State<_OptionPickerBody<T>> {
  late T _current = widget.initial;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        M3EList(
          itemCount: widget.options.length,
          // M3EListItem exposes no selected/checked semantics outside the
          // list's selection mode, so the state goes in the spoken label.
          semanticLabelBuilder: (index) {
            final option = widget.options[index];
            final label = widget.labelOf(option);
            return option == _current
                ? '$label, ${AppLocalizations.of(context).a11ySelected}'
                : label;
          },
          // Inside an M3EList the row's own onTap is not consulted: the list
          // mediates taps by index (M3EListTapBinder).
          onTap: (index) {
            final option = widget.options[index];
            setState(() => _current = option);
            widget.onSelected(option);
            if (widget.previewOf == null) {
              Navigator.of(context).pop(option);
            }
          },
          itemBuilder: (context, index) {
            final option = widget.options[index];
            final isSelected = option == _current;
            return M3EListItem(
              headline: widget.labelOf(option),
              supportingText: widget.summaryOf?.call(option),
              selected: isSelected,
              trailing: isSelected ? const Icon(M3EIcons.check) : null,
            );
          },
        ),
        if (widget.previewOf != null && widget.options.isNotEmpty) ...[
          const SizedBox(height: 24),
          SpringSwitcher(
            switchKey: _current,
            child: widget.previewOf!(_current),
          ),
        ],
      ],
    );
  }
}
