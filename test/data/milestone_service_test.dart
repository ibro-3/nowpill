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

  test('the milestone ladder is strictly ascending and spans a year', () {
    const milestones = MilestoneService.milestones;
    expect(milestones, isNotEmpty);
    for (var i = 1; i < milestones.length; i++) {
      expect(
        milestones[i],
        greaterThan(milestones[i - 1]),
        reason: 'milestones must stay ascending: $milestones',
      );
    }
    expect(milestones, contains(365));
  });

  test('consume reports the 365-day milestone once', () async {
    // Walk the ladder: each milestone is consumed in order for one habit.
    for (final milestone in [7, 30, 100]) {
      expect(
        await MilestoneService.consume('habit-year', milestone),
        milestone,
      );
    }
    expect(await MilestoneService.consume('habit-year', 365), 365);
    expect(await MilestoneService.consume('habit-year', 400), isNull);
  });
}
