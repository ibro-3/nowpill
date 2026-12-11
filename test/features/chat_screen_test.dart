import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/chat_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/test_database.dart';

/// End-to-end widget coverage for the personal chat destination.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'settings.onboardingComplete': true,
      'settings.motionMode': 'standard',
    });
  });

  Future<void> boot(WidgetTester tester, AppDatabase db) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const NowPillApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('To me').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> cleanup(WidgetTester tester, AppDatabase db) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();
  }

  /// Matches the quote block rendered above a reply's body.
  Finder quoteBlocks() => find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith('chat-quote-'),
  );

  testWidgets('empty stream offers a single primary action', (tester) async {
    final db = createTestDatabase();
    await boot(tester, db);

    expect(find.text('A quiet corner for your thoughts'), findsOneWidget);
    expect(
      find.widgetWithText(M3EButton, 'Write your first note'),
      findsOneWidget,
    );
    expect(find.byType(M3ETextField), findsOneWidget);

    await cleanup(tester, db);
  });

  testWidgets('sending a note appends it and clearing disables Send', (
    tester,
  ) async {
    final db = createTestDatabase();
    await boot(tester, db);

    // The merged semantics node sits above the M3EIconButton (AppIconButton
    // merges the tooltip label onto the tappable node), so search downward.
    final sendButton = find
        .descendant(
          of: find.bySemanticsLabel('Send note').last,
          matching: find.byType(M3EIconButton),
        )
        .last;
    expect(
      tester.widget<M3EIconButton>(sendButton).onPressed,
      isNull,
      reason: 'Send is disabled while the composer is empty',
    );
    await tester.enterText(find.byType(M3ETextField), '  remember the milk  ');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('remember the milk'), findsOneWidget);
    // The day heading shares its label with the Today nav destination.
    expect(find.text('Today'), findsNWidgets(2));
    expect(find.byType(M3ETextField), findsOneWidget);

    await cleanup(tester, db);
  });

  testWidgets('a note can be deleted after confirmation', (tester) async {
    final db = createTestDatabase();
    await boot(tester, db);

    await tester.enterText(find.byType(M3ETextField), 'delete me');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('delete me'), findsOneWidget);

    await tester.longPress(find.text('delete me'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('chat-action-delete')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Delete note?'), findsOneWidget);

    await tester.tap(find.widgetWithText(M3EButton, 'Delete').last);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('delete me'), findsNothing);

    await cleanup(tester, db);
  });

  testWidgets('a reply whose parent was deleted renders without a quote', (
    tester,
  ) async {
    final db = createTestDatabase();
    final repo = ChatRepository(db);
    await repo.create('parent note');
    final parent = (await repo.getAll()).single;
    await repo.create('orphan reply', parentUuid: parent.uuid);
    await repo.delete(parent.id);

    await boot(tester, db);

    expect(find.text('orphan reply'), findsOneWidget);
    expect(quoteBlocks(), findsNothing);
    expect(find.text('parent note'), findsNothing);
    expect(tester.takeException(), isNull);

    await cleanup(tester, db);
  });

  testWidgets('long-press a note, reply, and see the quote', (tester) async {
    final db = createTestDatabase();
    await boot(tester, db);

    await tester.enterText(find.byType(M3ETextField), 'first');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump(const Duration(milliseconds: 400));

    await tester.longPress(find.text('first'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byKey(const ValueKey('chat-action-reply')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chat-action-reply')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Replying to'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-cancel-reply')), findsOneWidget);

    await tester.enterText(find.byType(M3ETextField), 'answer');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('answer'), findsOneWidget);
    expect(find.text('Replying to'), findsNothing);
    final quote = quoteBlocks();
    expect(quote, findsOneWidget);
    expect(
      find.descendant(of: quote, matching: find.text('first')),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(quote).dy,
      lessThan(tester.getTopLeft(find.text('answer')).dy),
      reason: 'the quote sits above the reply body',
    );

    await cleanup(tester, db);
  });

  testWidgets('swiping a bubble left starts a reply', (tester) async {
    final db = createTestDatabase();
    await boot(tester, db);

    await tester.enterText(find.byType(M3ETextField), 'first');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump(const Duration(milliseconds: 400));

    await tester.drag(find.text('first'), const Offset(-300, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('Replying to'), findsOneWidget);
    // One body in the bubble (it stays in the stream) and one in the strip.
    expect(find.text('first'), findsNWidgets(2));

    await cleanup(tester, db);
  });

  testWidgets('long-press menu copies the note body', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments;
          if (args is Map) copied = args['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    final db = createTestDatabase();
    await boot(tester, db);

    await tester.enterText(find.byType(M3ETextField), 'remember the milk');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump(const Duration(milliseconds: 400));

    await tester.longPress(find.text('remember the milk'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('chat-action-copy')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(copied, 'remember the milk');

    await cleanup(tester, db);
  });

  testWidgets('chat renders without overflow at 2x text on a 320dp phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(() => tester.platformDispatcher.textScaleFactorTestValue = 1.0);

    final db = createTestDatabase();
    await ChatRepository(db).create(
      'A long note that has to wrap onto many lines at twice the text size '
              'inside a bubble that is at most most of the pane wide. ' *
          4,
    );
    await boot(tester, db);
    expect(tester.takeException(), isNull, reason: 'chat overflowed');
    await cleanup(tester, db);
  });
}
