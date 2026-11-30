import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/achievements/milestone_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('crossed returns the highest new milestone only', () {
    expect(MilestoneService.crossed(6, 0), isNull);
    expect(MilestoneService.crossed(7, 0), 7);
    expect(MilestoneService.crossed(35, 7), 30);
    expect(MilestoneService.crossed(100, 30), 100);
    expect(MilestoneService.crossed(120, 100), isNull);
  });

  test('consume fires once per habit and milestone', () async {
    expect(await MilestoneService.consume('habit-1', 7), 7);
    expect(await MilestoneService.consume('habit-1', 8), isNull);
    expect(await MilestoneService.consume('habit-2', 7), 7);
    expect(await MilestoneService.consume('habit-1', 30), 30);
  });
}
