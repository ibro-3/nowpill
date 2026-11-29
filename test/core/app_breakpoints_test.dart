import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/core/layout/app_breakpoints.dart';

void main() {
  group('AppBreakpoints.ofWidth', () {
    test('uses the published M3 window-class boundaries', () {
      expect(AppBreakpoints.ofWidth(599), AppWindowSize.compact);
      expect(AppBreakpoints.ofWidth(600), AppWindowSize.medium);
      expect(AppBreakpoints.ofWidth(839), AppWindowSize.medium);
      expect(AppBreakpoints.ofWidth(840), AppWindowSize.expanded);
      expect(AppBreakpoints.ofWidth(1199), AppWindowSize.expanded);
      expect(AppBreakpoints.ofWidth(1200), AppWindowSize.large);
      expect(AppBreakpoints.ofWidth(1599), AppWindowSize.large);
      expect(AppBreakpoints.ofWidth(1600), AppWindowSize.extraLarge);
    });
  });

  group('AppBreakpoints spacing', () {
    test('margins are 16dp compact and 24dp from medium on', () {
      expect(AppBreakpoints.margin(599), 16);
      expect(AppBreakpoints.margin(600), 24);
      expect(AppBreakpoints.margin(1440), 24);
    });

    test('fixed panes are 360dp expanded and 412dp large', () {
      expect(AppBreakpoints.fixedPaneWidth(AppWindowSize.compact), isNull);
      expect(AppBreakpoints.fixedPaneWidth(AppWindowSize.medium), isNull);
      expect(AppBreakpoints.fixedPaneWidth(AppWindowSize.expanded), 360);
      expect(AppBreakpoints.fixedPaneWidth(AppWindowSize.large), 412);
      expect(AppBreakpoints.fixedPaneWidth(AppWindowSize.extraLarge), 412);
    });
  });
}
