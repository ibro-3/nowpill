import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/heatmap.dart';
import 'package:nowpill/features/habits/widgets/heatmap_semantics.dart';
import 'package:nowpill/l10n/generated/app_localizations_en.dart';

/// Every heatmap state has spoken wording, except the neutral ones.
void main() {
  final l10n = AppLocalizationsEn();

  test('every state is labelled except unscheduled and inactive', () {
    for (final state in HeatmapDayState.values) {
      final label = heatmapStateLabel(l10n, state);
      if (state == HeatmapDayState.unscheduled ||
          state == HeatmapDayState.inactive) {
        expect(label, isEmpty, reason: '$state is neutral and stays silent');
      } else {
        expect(label, isNotEmpty, reason: '$state needs a spoken label');
      }
    }
  });
}
