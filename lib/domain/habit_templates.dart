import 'enums.dart';

/// One starter habit offered by the template catalogue (onboarding grid and
/// the editor's "Start from template" entry).
///
/// [nameKey] is a localization key resolved by the presentation layer
/// (`templateNameFor` in the template picker widget); [categoryKey] is one of
/// [kHabitTemplateCategories]. [colorRole] is an index into the habit palette
/// (`kHabitColors` in `habit_icons.dart`), kept as an integer so the domain
/// catalogue stays free of UI imports.
///
/// Every entry must construct a valid schedule through `scheduleFromFields`
/// and round-trip through the habit editor: as of Task 9 the editor offers
/// all five schedule types and persists [intervalDays] / [targetPerMonth],
/// so templates may use any of them (plus quit and measurable variants).
class HabitTemplate {
  const HabitTemplate({
    required this.id,
    required this.categoryKey,
    required this.nameKey,
    required this.kind,
    required this.scheduleType,
    this.weekdays,
    this.targetPerWeek,
    this.intervalDays,
    this.targetPerMonth,
    this.targetAmount,
    required this.iconKey,
    required this.colorRole,
  });

  /// Stable catalogue id (also the widget-key suffix in pickers).
  final String id;

  /// One of [kHabitTemplateCategories].
  final String categoryKey;

  /// Localization key for the template's display name.
  final String nameKey;

  final HabitKind kind;
  final HabitScheduleType scheduleType;

  /// ISO weekdays (1 = Mon … 7 = Sun) for a weekdays schedule.
  final List<int>? weekdays;

  /// Weekly completion goal for a weekly-target schedule.
  final int? targetPerWeek;

  /// Every-N-days interval for an everyNDays schedule (editor range 2–14).
  final int? intervalDays;

  /// Monthly completion goal for a monthlyTarget schedule (editor range 1–31).
  final int? targetPerMonth;

  /// Optional numeric daily goal for measurable build habits.
  final double? targetAmount;

  /// Key into the curated habit icon set.
  final String iconKey;

  /// Index into the habit color palette.
  final int colorRole;
}

/// Template categories in picker display order.
const List<String> kHabitTemplateCategories = [
  'health',
  'mind',
  'work',
  'home',
  'quit',
];

/// The catalogue templates for one category, in catalogue order.
List<HabitTemplate> habitTemplatesForCategory(String categoryKey) => [
  for (final t in kHabitTemplates)
    if (t.categoryKey == categoryKey) t,
];

/// The template catalogue: original names and copy, Strides-pattern breadth
/// across health, mind, work, home, and quit. The first three entries are
/// the long-standing Drink water / Move / Read starters (reusing their
/// existing `starter*` localization keys).
const List<HabitTemplate> kHabitTemplates = [
  // Health — the first three are the onboarding starter habits.
  HabitTemplate(
    id: 'water',
    categoryKey: 'health',
    nameKey: 'starterWater',
    kind: HabitKind.build,
    scheduleType: HabitScheduleType.daily,
    targetAmount: 8,
    iconKey: 'water',
    colorRole: 7,
  ),
  HabitTemplate(
    id: 'move',
    categoryKey: 'health',
    nameKey: 'starterMove',
    kind: HabitKind.build,
    scheduleType: HabitScheduleType.daily,
    iconKey: 'run',
    colorRole: 0,
  ),
  HabitTemplate(
    id: 'read',
    categoryKey: 'health',
    nameKey: 'starterRead',
    kind: HabitKind.build,
    scheduleType: HabitScheduleType.daily,
    iconKey: 'read',
    colorRole: 3,
  ),
  HabitTemplate(
    id: 'vitamins',
    categoryKey: 'health',
    nameKey: 'templateVitamins',
    kind: HabitKind.build,
    scheduleType: HabitScheduleType.everyNDays,
    intervalDays: 2,
    iconKey: 'eat',
    colorRole: 2,
  ),
  HabitTemplate(
    id: 'stretch',
    categoryKey: 'health',
    nameKey: 'templateStretch',
    kind: HabitKind.build,
    scheduleType: HabitScheduleType.daily,
    iconKey: 'sun',
    colorRole: 2,
  ),
  HabitTemplate(
    id: 'walk',
    categoryKey: 'health',
    nameKey: 'templateWalk',
    kind: HabitKind.build,
    scheduleType: HabitScheduleType.weekdays,
    weekdays: [1, 2, 3, 4, 5],
    iconKey: 'walk',
    colorRole: 6,
  ),
  // Mind.
  HabitTemplate(
    id: 'meditate',
    categoryKey: 'mind',
    nameKey: 'templateMeditate',
    kind: HabitKind.build,
    scheduleType: HabitScheduleType.daily,
    iconKey: 'meditate',
    colorRole: 4,
  ),
  HabitTemplate(
    id: 'journal',
    categoryKey: 'mind',
    nameKey: 'templateJournal',
    kind: HabitKind.build,
    scheduleType: HabitScheduleType.daily,
    iconKey: 'mind',
    colorRole: 1,
  ),
  HabitTemplate(
    id: 'screen-free',
    categoryKey: 'mind',
    nameKey: 'templateScreenFree',
    kind: HabitKind.build,
    scheduleType: HabitScheduleType.daily,
    iconKey: 'sleep',
    colorRole: 5,
  ),
  HabitTemplate(
    id: 'study',
    categoryKey: 'mind',
    nameKey: 'templateStudy',
    kind: HabitKind.build,
    scheduleType: HabitScheduleType.weekdays,
    weekdays: [1, 2, 3, 4, 5],
    iconKey: 'read',
    colorRole: 4,
  ),
  // Work.
  HabitTemplate(
    id: 'focus',
    categoryKey: 'work',
    nameKey: 'templateFocus',
    kind: HabitKind.build,
    scheduleType: HabitScheduleType.weekdays,
    weekdays: [1, 2, 3, 4, 5],
    iconKey: 'code',
    colorRole: 3,
  ),
  HabitTemplate(
    id: 'plan-week',
    categoryKey: 'work',
    nameKey: 'templatePlanWeek',
    kind: HabitKind.build,
    scheduleType: HabitScheduleType.weeklyTarget,
    targetPerWeek: 4,
    iconKey: 'mind',
    colorRole: 1,
  ),
  HabitTemplate(
    id: 'shutdown',
    categoryKey: 'work',
    nameKey: 'templateShutdown',
    kind: HabitKind.build,
    scheduleType: HabitScheduleType.weekdays,
    weekdays: [1, 2, 3, 4, 5],
    iconKey: 'spark',
    colorRole: 2,
  ),
  // Home.
  HabitTemplate(
    id: 'tidy',
    categoryKey: 'home',
    nameKey: 'templateTidy',
    kind: HabitKind.build,
    scheduleType: HabitScheduleType.daily,
    iconKey: 'spark',
    colorRole: 6,
  ),
  HabitTemplate(
    id: 'wash-up',
    categoryKey: 'home',
    nameKey: 'templateWashUp',
    kind: HabitKind.build,
    scheduleType: HabitScheduleType.daily,
    iconKey: 'eat',
    colorRole: 2,
  ),
  HabitTemplate(
    id: 'houseplants',
    categoryKey: 'home',
    nameKey: 'templateHouseplants',
    kind: HabitKind.build,
    scheduleType: HabitScheduleType.weeklyTarget,
    targetPerWeek: 2,
    iconKey: 'plant',
    colorRole: 6,
  ),
  // Quit.
  HabitTemplate(
    id: 'no-sugar',
    categoryKey: 'quit',
    nameKey: 'templateNoSugar',
    kind: HabitKind.quit,
    scheduleType: HabitScheduleType.daily,
    iconKey: 'eat',
    colorRole: 1,
  ),
  HabitTemplate(
    id: 'no-scrolling',
    categoryKey: 'quit',
    nameKey: 'templateNoScrolling',
    kind: HabitKind.quit,
    scheduleType: HabitScheduleType.daily,
    iconKey: 'mind',
    colorRole: 5,
  ),
];
