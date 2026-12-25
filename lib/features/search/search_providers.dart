import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/platform/logged_async_value.dart';
import '../../data/db/app_database.dart';
import '../../domain/search.dart';
import '../chat/chat_providers.dart';
import '../habits/habit_providers.dart';
import '../journal/daily_note_providers.dart';

part 'search_providers.g.dart';

/// The current search query (empty = show hints, not results). Not keepAlive:
/// each visit to the search screen starts fresh.
@Riverpod(keepAlive: false)
class SearchQueryNotifier extends _$SearchQueryNotifier {
  @override
  String build() => '';

  void set(String query) => state = query;
}

/// Grouped search results, recomputed reactively on query or data changes.
class SearchResults {
  const SearchResults({
    this.habits = const [],
    this.notes = const [],
    this.journal = const [],
  });

  final List<Habit> habits;
  final List<ChatNote> notes;

  /// Standalone daily journal entries whose note matched (newest first).
  final List<DailyNote> journal;

  bool get isEmpty => habits.isEmpty && notes.isEmpty && journal.isEmpty;
  int get total => habits.length + notes.length + journal.length;
}

/// Live search over habits (name/notes), chat notes (body) and daily journal
/// entries (note). Case/diacritic-insensitive substring match.
final searchResultsProvider = Provider<SearchResults>((ref) {
  final query = ref.watch(searchQueryProvider);
  if (query.trim().isEmpty) return const SearchResults();

  final habits = ref.watch(activeHabitsProvider).loggedValue ?? const <Habit>[];
  final notes =
      ref.watch(allChatNotesProvider).loggedValue ?? const <ChatNote>[];
  final journal =
      ref.watch(dailyNotesProvider).loggedValue ?? const <DailyNote>[];

  return SearchResults(
    habits: habits
        .where((h) => searchMatchesAny(query, [h.name, h.notes]))
        .toList(),
    notes: notes.where((n) => searchMatches(query, n.body)).toList(),
    journal: journal
        .where((n) => n.note != null && searchMatches(query, n.note!))
        .toList(),
  );
});
