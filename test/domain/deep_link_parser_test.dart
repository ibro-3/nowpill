import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/deep_link_parser.dart';

void main() {
  group('AppDeepLinks.toRoute', () {
    test('maps custom-scheme links to entity routes', () {
      expect(AppDeepLinks.toRoute(AppDeepLinks.habit(12)), '/habits/12');
      expect(AppDeepLinks.toRoute('nowpill://open/tasks/7'), isNull);
      expect(
        AppDeepLinks.toRoute(AppDeepLinks.settings('motion')),
        '/settings/motion',
      );
    });

    test('opens the planner', () {
      // The planner is a sheet on Today now; the deep link lands on Today.
      expect(AppDeepLinks.toRoute('nowpill://open/planner'), '/today');
      expect(AppDeepLinks.toRoute('/planner'), '/today');
    });

    test('opens the new-habit editor and the runner handoff', () {
      expect(
        AppDeepLinks.toRoute('nowpill://open/habits/new'),
        '/habits?new=1',
      );
      expect(AppDeepLinks.toRoute('nowpill://open/runner'), '/today?runner=1');
    });

    test('preserves the routine query on runner and habits links', () {
      expect(
        AppDeepLinks.toRoute('nowpill://open/runner?routine=3'),
        '/today?runner=1&routine=3',
      );
      expect(
        AppDeepLinks.toRoute('nowpill://open/habits?routine=3'),
        '/habits?routine=3',
      );
      expect(
        AppDeepLinks.toRoute('nowpill://open/runner?routine=abc'),
        '/today?runner=1',
      );
      expect(
        AppDeepLinks.toRoute('nowpill://open/habits?routine=abc'),
        '/habits',
      );
    });

    test('supports the legacy iOS widget link', () {
      expect(AppDeepLinks.toRoute('nowpill://today'), '/today');
    });

    test('preserves the search query', () {
      final link = AppDeepLinks.search('agua con limón');
      expect(
        AppDeepLinks.toRoute(link),
        '/search?q=${Uri.encodeComponent('agua con limón')}',
      );
    });

    test('accepts plain in-app paths', () {
      expect(AppDeepLinks.toRoute('/stats'), '/stats');
      expect(AppDeepLinks.toRoute('/habits/archived'), '/habits/archived');
    });

    test('ignores unrelated, malformed and empty links', () {
      expect(AppDeepLinks.toRoute(null), isNull);
      expect(AppDeepLinks.toRoute(''), isNull);
      expect(AppDeepLinks.toRoute('https://example.com/habits/1'), isNull);
      expect(AppDeepLinks.toRoute('nowpill://unknown/habits/1'), isNull);
      expect(AppDeepLinks.toRoute('habits/1'), isNull);
    });
  });

  group('AppDeepLinks.routeForReminderPayload', () {
    test('routes habit reminders to their entity; task payloads are gone', () {
      expect(
        AppDeepLinks.routeForReminderPayload('habit:12:2026-11-28:Drink water'),
        '/habits/12',
      );
      expect(
        AppDeepLinks.routeForReminderPayload('task:7:Submit report'),
        isNull,
      );
    });

    test('rejects malformed payloads', () {
      expect(AppDeepLinks.routeForReminderPayload(null), isNull);
      expect(
        AppDeepLinks.routeForReminderPayload('habit:x:2026-11-28'),
        isNull,
      );
      expect(AppDeepLinks.routeForReminderPayload('snooze:1'), isNull);
    });
  });
}
