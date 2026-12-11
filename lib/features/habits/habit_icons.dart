import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import '../../l10n/generated/app_localizations.dart';

/// A curated habit icon, keyed by a stable string stored in the database.
class HabitIcon {
  const HabitIcon(this.key, this.icon, this.label);

  final String key;
  final IconData icon;
  final String label;
}

/// The curated icon set offered in the habit editor. Keys are persisted, so
/// they must remain stable across releases.
const List<HabitIcon> kHabitIcons = [
  HabitIcon('spark', M3EIcons.auto_awesome, 'Spark'),
  HabitIcon('run', M3EIcons.directions_run, 'Run'),
  HabitIcon('walk', M3EIcons.directions_walk, 'Walk'),
  HabitIcon('fitness', M3EIcons.fitness_center, 'Fitness'),
  HabitIcon('meditate', M3EIcons.self_improvement, 'Meditate'),
  HabitIcon('read', M3EIcons.menu_book, 'Read'),
  HabitIcon('water', M3EIcons.water_drop, 'Water'),
  HabitIcon('sleep', M3EIcons.bedtime, 'Sleep'),
  HabitIcon('eat', M3EIcons.restaurant, 'Eat well'),
  HabitIcon('music', M3EIcons.music_note, 'Music'),
  HabitIcon('code', M3EIcons.code, 'Code'),
  HabitIcon('art', M3EIcons.palette, 'Art'),
  HabitIcon('plant', M3EIcons.local_florist, 'Plant'),
  HabitIcon('sun', M3EIcons.wb_sunny, 'Morning'),
  HabitIcon('heart', M3EIcons.favorite, 'Self-care'),
  HabitIcon('mind', M3EIcons.psychology, 'Mind'),
  HabitIcon('shower', M3EIcons.shower, 'Shower'),
  HabitIcon('meds', M3EIcons.medication, 'Meds'),
  HabitIcon('journal', M3EIcons.edit_note, 'Journal'),
  HabitIcon('study', M3EIcons.school, 'Study'),
  HabitIcon('language', M3EIcons.translate, 'Language'),
  HabitIcon('bike', M3EIcons.directions_bike, 'Bike'),
  HabitIcon('swim', M3EIcons.pool, 'Swim'),
  HabitIcon('stretch', M3EIcons.sports_gymnastics, 'Stretch'),
  HabitIcon('cook', M3EIcons.soup_kitchen, 'Cook'),
  HabitIcon('tidy', M3EIcons.cleaning_services, 'Tidy'),
  HabitIcon('money', M3EIcons.savings, 'Money'),
  HabitIcon('pet', M3EIcons.pets, 'Pet'),
  HabitIcon('work', M3EIcons.work, 'Work'),
  HabitIcon('kindness', M3EIcons.volunteer_activism, 'Kindness'),
  HabitIcon('coffee', M3EIcons.coffee, 'Coffee'),
  HabitIcon('connect', M3EIcons.handshake, 'Connect'),
];

/// Resolves a stored icon key to its icon data, falling back to the spark.
IconData habitIconForKey(String key) {
  for (final h in kHabitIcons) {
    if (h.key == key) return h.icon;
  }
  return M3EIcons.auto_awesome;
}

/// Localized label for a stored icon key (falls back to the English label).
String habitIconLabel(AppLocalizations l10n, String key) {
  return switch (key) {
    'spark' => l10n.iconSpark,
    'run' => l10n.iconRun,
    'walk' => l10n.iconWalk,
    'fitness' => l10n.iconFitness,
    'meditate' => l10n.iconMeditate,
    'read' => l10n.iconRead,
    'water' => l10n.iconWater,
    'sleep' => l10n.iconSleep,
    'eat' => l10n.iconEat,
    'music' => l10n.iconMusic,
    'code' => l10n.iconCode,
    'art' => l10n.iconArt,
    'plant' => l10n.iconPlant,
    'sun' => l10n.iconSun,
    'heart' => l10n.iconHeart,
    'mind' => l10n.iconMind,
    'shower' => l10n.iconShower,
    'meds' => l10n.iconMeds,
    'journal' => l10n.iconJournal,
    'study' => l10n.iconStudy,
    'language' => l10n.iconLanguage,
    'bike' => l10n.iconBike,
    'swim' => l10n.iconSwim,
    'stretch' => l10n.iconStretch,
    'cook' => l10n.iconCook,
    'tidy' => l10n.iconTidy,
    'money' => l10n.iconMoney,
    'pet' => l10n.iconPet,
    'work' => l10n.iconWork,
    'kindness' => l10n.iconKindness,
    'coffee' => l10n.iconCoffee,
    'connect' => l10n.iconConnect,
    _ => key,
  };
}

/// Brand color choices for habits (ARGB).
const List<int> kHabitColors = [
  0xFF2DD4A8, // mint
  0xFFFF6B5E, // coral
  0xFFFFB454, // amber
  0xFF5B8DEF, // blue
  0xFF9B6DFF, // violet
  0xFFEF5DA8, // pink
  0xFF4CB944, // green
  0xFF00B4D8, // cyan
];
