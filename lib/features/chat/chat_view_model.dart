import '../../core/format/app_format.dart';
import '../../data/db/app_database.dart';
import '../../domain/date_utils.dart';
import '../../l10n/generated/app_localizations.dart';

/// One calendar-day section of the personal chat stream.
class ChatDayGroup {
  const ChatDayGroup({required this.dateKey, required this.notes});

  /// Local day in `yyyy-MM-dd` form (the grouping key).
  final String dateKey;
  final List<ChatNote> notes;
}

/// The chat stream grouped into days, oldest first.
class ChatViewModel {
  const ChatViewModel({required this.groups});

  static const ChatViewModel empty = ChatViewModel(groups: []);

  final List<ChatDayGroup> groups;

  int get count => groups.fold(0, (sum, g) => sum + g.notes.length);
}

/// The heading for a day group: Today / Yesterday by local calendar day,
/// otherwise the full localized date.
///
/// [now] comes from the midnight-aware clock, so the labels roll over at
/// midnight, and "yesterday" is the previous calendar day, not 24 hours back
/// (which lands on the wrong day across a DST transition).
String chatDayLabel({
  required String dateKey,
  required DateTime now,
  required AppLocalizations l10n,
  required String locale,
}) {
  if (dateKey == formatDate(now)) return l10n.chatToday;
  if (dateKey == formatDate(previousDay(now))) return l10n.chatYesterday;
  return AppFormat.fullDate(parseDate(dateKey), locale);
}

/// Pure derivation of day sections from note rows.
///
/// Notes are stored as UTC millis but grouped by *local* calendar day, so a
/// note sent just after midnight appears under the new day. Days and notes are
/// oldest-first, so the stream reads top-to-bottom like a conversation, with
/// the newest note next to the composer.
ChatViewModel computeChatViewModel(List<ChatNote> notes) {
  if (notes.isEmpty) return ChatViewModel.empty;
  // Ties break on id: a reply created in the same millisecond as its parent
  // still renders below it.
  final sorted = [...notes]
    ..sort((a, b) {
      final byTime = a.createdAt.compareTo(b.createdAt);
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });
  final byDay = <String, List<ChatNote>>{};
  for (final note in sorted) {
    final key = formatDate(note.createdAt.toLocal());
    (byDay[key] ??= []).add(note);
  }
  return ChatViewModel(
    groups: [
      for (final entry in byDay.entries)
        ChatDayGroup(dateKey: entry.key, notes: entry.value),
    ],
  );
}
