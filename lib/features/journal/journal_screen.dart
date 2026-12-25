import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/date_utils.dart';
import 'daily_note_sheet.dart';

/// Full-page daily journal entry for one day, opened from Stats or a deep
/// link. Wraps [DailyNoteSheet] in a scaffold so the route has a home.
class JournalScreen extends ConsumerWidget {
  const JournalScreen({super.key, required this.date});

  /// Local calendar day (`yyyy-MM-dd`).
  final String date;

  /// Today's date key, for routes without an explicit `?date=`.
  factory JournalScreen.today() =>
      JournalScreen(date: formatDate(DateTime.now()));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: Text(date)),
      body: SafeArea(
        child: SingleChildScrollView(child: DailyNoteSheet(date: date)),
      ),
    );
  }
}
