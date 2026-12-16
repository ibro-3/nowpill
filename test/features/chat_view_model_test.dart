import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/features/chat/chat_providers.dart';
import 'package:nowpill/features/chat/chat_view_model.dart';
import 'package:nowpill/l10n/generated/app_localizations_en.dart';

/// Pure day grouping for the chat stream.
void main() {
  ChatNote note(int id, DateTime createdAt) => ChatNote(
    id: id,
    uuid: 'u$id',
    createdAt: createdAt,
    updatedAt: createdAt,
    body: 'note $id',
  );

  test('empty stream has no groups', () {
    expect(computeChatViewModel(const []).groups, isEmpty);
    expect(computeChatViewModel(const []).count, 0);
  });

  test('groups by local calendar day, oldest note first', () {
    final vm = computeChatViewModel([
      note(3, DateTime(2026, 11, 25, 10)),
      note(1, DateTime(2026, 11, 24, 9)),
      note(2, DateTime(2026, 11, 25, 9)),
    ]);

    expect(vm.groups.map((g) => g.dateKey), ['2026-11-24', '2026-11-25']);
    expect(vm.groups.last.notes.map((n) => n.body), [
      'note 2',
      'note 3',
    ], reason: 'oldest note in a day comes first');
    expect(vm.count, 3);
  });

  test('a note just after midnight moves to the next day', () {
    final vm = computeChatViewModel([
      note(2, DateTime(2026, 11, 25, 0, 1)),
      note(1, DateTime(2026, 11, 24, 23, 59)),
    ]);
    expect(vm.groups.map((g) => g.dateKey), ['2026-11-24', '2026-11-25']);
  });

  test('mounted history grows one page at a time', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(chatHistorySizeProvider), chatPageSize);
    container.read(chatHistorySizeProvider.notifier).loadOlder();
    expect(container.read(chatHistorySizeProvider), chatPageSize * 2);
  });

  group('chatDayLabel', () {
    final l10n = AppLocalizationsEn();
    setUpAll(() => initializeDateFormatting('en'));

    test('today and yesterday are calendar days', () {
      final now = DateTime(2026, 12, 17, 0, 30);
      expect(
        chatDayLabel(
          dateKey: '2026-12-17',
          now: now,
          l10n: l10n,
          locale: 'en',
        ),
        l10n.chatToday,
      );
      expect(
        chatDayLabel(
          dateKey: '2026-12-16',
          now: now,
          l10n: l10n,
          locale: 'en',
        ),
        l10n.chatYesterday,
      );
    });

    test('yesterday is not "24 hours ago" across a DST change', () {
      // US spring-forward is 2026-03-08. At 00:30 the next day, subtracting
      // 24 hours lands on 2026-03-07 23:30, which would mislabel the 8th.
      // Run under TZ=America/New_York to exercise the transition.
      final now = DateTime(2026, 3, 9, 0, 30);
      expect(
        chatDayLabel(
          dateKey: '2026-03-08',
          now: now,
          l10n: l10n,
          locale: 'en',
        ),
        l10n.chatYesterday,
      );
    });

    test('older days fall back to the full localized date', () {
      final now = DateTime(2026, 12, 17, 12);
      expect(
        chatDayLabel(
          dateKey: '2026-12-01',
          now: now,
          l10n: l10n,
          locale: 'en',
        ),
        contains('December'),
      );
    });
  });
}
