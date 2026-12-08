import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/insights_engine.dart';

void main() {
  test(
    'earnedTrophies returns every threshold at or below the best streak',
    () {
      expect(earnedTrophies(0), isEmpty);
      expect(earnedTrophies(6), isEmpty);
      expect(earnedTrophies(7), [7]);
      expect(earnedTrophies(29), [7, 14, 28]);
      expect(earnedTrophies(400), trophyThresholds);
    },
  );
}
