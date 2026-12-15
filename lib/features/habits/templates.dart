import '../../data/repositories/habit_repository.dart';
import '../../domain/date_utils.dart';
import '../../domain/enums.dart';
import '../../l10n/generated/app_localizations.dart';
import 'habit_icons.dart';

/// One habit in a template pack. Names are resolved through l10n by
/// [templatePacks]; everything else is stored habit configuration.
class TemplateHabit {
  const TemplateHabit({
    required this.name,
    required this.iconKey,
    this.scheduleType = HabitScheduleType.daily,
    this.intervalDays,
    this.targetPerWeek,
    this.targetAmount,
  });

  final String name;
  final String iconKey;
  final HabitScheduleType scheduleType;
  final int? intervalDays;
  final int? targetPerWeek;
  final double? targetAmount;
}

/// Stable identity for a pack, independent of its localized title and of its
/// position in [templatePacks].
enum TemplatePackId { morningCalm, movement, eveningWindDown }

/// A named bundle of habits applied in one go. [challengeDays] set turns
/// the pack into a challenge: every habit gets that inclusive end date.
class TemplatePack {
  const TemplatePack({
    required this.id,
    required this.title,
    required this.routineName,
    required this.habits,
    this.challengeDays,
  });

  final TemplatePackId id;
  final String title;
  final String routineName;
  final List<TemplateHabit> habits;
  final int? challengeDays;
}

/// The "what do you want more of?" choices offered at the end of onboarding.
enum StarterIntent { calm, energy, focus }

/// The template pack that seeds [intent]. Callers pass the catalog from
/// [templatePacks] so the pack stays localized.
TemplatePack packForIntent(List<TemplatePack> packs, StarterIntent intent) {
  final id = switch (intent) {
    StarterIntent.calm => TemplatePackId.morningCalm,
    StarterIntent.energy => TemplatePackId.movement,
    StarterIntent.focus => TemplatePackId.eveningWindDown,
  };
  return packs.firstWhere((pack) => pack.id == id);
}

/// The starter catalog. Localized through [l10n] at call time.
List<TemplatePack> templatePacks(AppLocalizations l10n) => [
  TemplatePack(
    id: TemplatePackId.morningCalm,
    title: l10n.templatePackMorning,
    routineName: l10n.templatePackMorning,
    habits: [
      TemplateHabit(name: l10n.starterWater, iconKey: 'water'),
      TemplateHabit(name: l10n.templateStretch, iconKey: 'fitness'),
      TemplateHabit(
        name: l10n.templateRead10,
        iconKey: 'read',
        targetAmount: 10,
      ),
      TemplateHabit(name: l10n.iconMeditate, iconKey: 'meditate'),
    ],
  ),
  TemplatePack(
    id: TemplatePackId.movement,
    title: l10n.templatePackMovement,
    routineName: l10n.templatePackMovement,
    challengeDays: 28,
    habits: [
      TemplateHabit(name: l10n.templateWalk, iconKey: 'walk'),
      TemplateHabit(
        name: l10n.templateWorkout,
        iconKey: 'fitness',
        scheduleType: HabitScheduleType.weeklyTarget,
        targetPerWeek: 3,
      ),
      TemplateHabit(
        name: l10n.templateStretch,
        iconKey: 'fitness',
        scheduleType: HabitScheduleType.intervalDays,
        intervalDays: 2,
      ),
    ],
  ),
  TemplatePack(
    id: TemplatePackId.eveningWindDown,
    title: l10n.templatePackEvening,
    routineName: l10n.templatePackEvening,
    habits: [
      TemplateHabit(name: l10n.templateScreensOff, iconKey: 'sleep'),
      TemplateHabit(name: l10n.templateJournal, iconKey: 'read'),
      TemplateHabit(name: l10n.templatePlanTomorrow, iconKey: 'plant'),
    ],
  ),
];

/// Applies [pack]: finds or creates its routine, then creates any habit
/// whose name is not already in that routine. Returns how many habits were
/// added (re-applying a pack adds 0).
Future<int> applyTemplate(HabitRepository repo, TemplatePack pack) async {
  final routines = await repo.getAllRoutines();
  int routineId;
  final existingRoutine = routines.where(
    (r) => r.name.toLowerCase() == pack.routineName.toLowerCase(),
  );
  if (existingRoutine.isNotEmpty) {
    routineId = existingRoutine.first.id;
  } else {
    routineId = await repo.createRoutine(
      pack.routineName,
      kHabitColors[routines.length % kHabitColors.length],
      sortOrder: routines.isEmpty
          ? 0
          : routines.map((r) => r.sortOrder).reduce((a, b) => a > b ? a : b) +
                1,
    );
  }

  final inRoutine = {
    for (final h in await repo.getAll())
      if (h.routineId == routineId) h.name.toLowerCase(),
  };
  final now = DateTime.now();
  final endDate = pack.challengeDays == null
      ? null
      : formatDate(
          DateTime(now.year, now.month, now.day + pack.challengeDays!),
        );

  var added = 0;
  for (final spec in pack.habits) {
    if (inRoutine.contains(spec.name.toLowerCase())) continue;
    final id = await repo.create(
      name: spec.name,
      color: kHabitColors[added % kHabitColors.length],
      iconKey: spec.iconKey,
      scheduleType: spec.scheduleType,
      intervalDays: spec.intervalDays,
      targetPerWeek: spec.targetPerWeek,
      targetAmount: spec.targetAmount,
      endDate: endDate,
    );
    await repo.setHabitRoutine(id, routineId);
    added++;
  }
  return added;
}
