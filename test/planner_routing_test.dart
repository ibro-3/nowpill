import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/core/router/app_router.dart';
import 'package:nowpill/domain/deep_link_parser.dart';

void main() {
  test('/today/planner no longer matches; /planner maps to today', () {
    final router = buildRouter();
    final nested = router.configuration.findMatch(Uri.parse('/today/planner'));
    expect(
      nested.matches.isEmpty,
      isTrue,
      reason: 'the planner is a sheet, not a route',
    );

    expect(AppDeepLinks.toRoute('/planner'), '/today');
    expect(AppDeepLinks.toRoute('nowpill://open/planner'), '/today');
  });
}
