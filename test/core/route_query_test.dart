import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/router/route_query.dart';

void main() {
  test('intValue parses only valid integers', () {
    expect(RouteQuery.intValue(const {'list': '12'}, 'list'), 12);
    expect(RouteQuery.intValue(const {'list': 'nope'}, 'list'), isNull);
    expect(RouteQuery.intValue(const {}, 'list'), isNull);
  });

  testWidgets('replace merges query params and removes null values', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/tasks?view=today&tag=3',
      routes: [
        GoRoute(
          path: '/tasks',
          builder: (context, state) => Column(
            children: [
              Text('view=${state.uri.queryParameters['view']}'),
              Text('tag=${state.uri.queryParameters['tag']}'),
              ElevatedButton(
                onPressed: () => RouteQuery.replace(
                  context,
                  updates: {'view': 'done', 'tag': null, 'list': '4'},
                ),
                child: const Text('apply'),
              ),
            ],
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pump();
    expect(find.text('view=today'), findsOneWidget);
    expect(find.text('tag=3'), findsOneWidget);

    await tester.tap(find.text('apply'));
    await tester.pump();
    await tester.pump();

    final uri = router.routeInformationProvider.value.uri;
    expect(uri.path, '/tasks');
    expect(uri.queryParameters, {'view': 'done', 'list': '4'});
  });
}
