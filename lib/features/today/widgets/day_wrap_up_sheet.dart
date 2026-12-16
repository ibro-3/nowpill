import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/layout/adaptive_sheet.dart';
import '../../../core/motion/spring_entrance.dart';
import '../../../core/platform/logged_async_value.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/settings/app_settings_provider.dart';
import '../../../core/theme/app_surfaces.dart';
import '../../../data/db/app_database.dart';
import '../../../data/repositories/chat_repository.dart';
import '../../../data/repositories/providers.dart';
import '../../../domain/date_utils.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../habits/habit_providers.dart';
import '../../planner/planner_activity.dart';
import '../../stats/stats_providers.dart';
import '../selected_day.dart';
import '../today_providers.dart';

/// Shared-preferences key holding the last calendar day the wrap-up opened.
///
/// Deliberately outside the `AppSettings` JSON: it is a once-a-day marker, not
/// a user preference, and it must never sync between devices.
const String kWrapUpLastShownKey = 'wrapUpLastShown';

/// Local hour after which the evening wrap-up may open.
const int kWrapUpHour = 20;

/// The evening ritual: a short summary of the day, one line to remember it by,
/// and a look at tomorrow.
///
/// It is a calm sheet, not a celebration: the hero motion budget stays with the
/// all-done banner and the milestone ceremony. Opened automatically at most
/// once per calendar day through [maybeShow].
class DayWrapUpSheet extends ConsumerStatefulWidget {
  const DayWrapUpSheet({this.now, super.key});

  /// Clock captured when the sheet opened, used for the tomorrow preview.
  /// Defaults to [DateTime.now].
  final DateTime? now;

  /// Opens the wrap-up when it is due, then closes over the user's action.
  ///
  /// Shows at most once per calendar day, only at/after [kWrapUpHour], only
  /// while the dashboard shows the real today, and only when
  /// [AppSettings.wrapUpEnabled] is on. [clock] is the test seam that mirrors
  /// the Today screen's clock.
  static Future<void> maybeShow(
    BuildContext context,
    WidgetRef ref, {
    DateTime Function()? clock,
  }) async {
    if (!ref.read(wrapUpAutoShowProvider)) return;
    final injected = clock;
    final now = injected != null ? injected() : ref.read(wrapUpClockProvider)();
    if (now.hour < kWrapUpHour) return;
    if (!ref.read(isViewingTodayProvider)) return;

    final settings = await _loadSettings(ref);
    if (settings == null || !settings.wrapUpEnabled) return;

    final SharedPreferences prefs;
    try {
      prefs = await SharedPreferences.getInstance();
    } catch (_) {
      // Preferences unavailable (e.g. a bare widget test): never block Today.
      return;
    }
    final dayKey = formatDate(now);
    if (prefs.getString(kWrapUpLastShownKey) == dayKey) return;
    if (!context.mounted) return;

    // Mark the day before presenting: the ritual is at most once per day even
    // if the sheet is dismissed or the app closes mid-animation.
    await prefs.setString(kWrapUpLastShownKey, dayKey);
    if (!context.mounted) return;

    final l10n = AppLocalizations.of(context);
    await M3EBottomSheet.showAdaptive<void>(
      context,
      title: l10n.wrapUpTitle,
      initialValue: M3EBottomSheetValue.expanded,
      builder: (_) => DayWrapUpSheet(now: now),
    );
  }

  /// Persisted settings, or null while/if they cannot be read.
  static Future<AppSettings?> _loadSettings(WidgetRef ref) async {
    try {
      return await ref.read(appSettingsProvider.future);
    } catch (_) {
      return null;
    }
  }

  @override
  ConsumerState<DayWrapUpSheet> createState() => _DayWrapUpSheetState();
}

class _DayWrapUpSheetState extends ConsumerState<DayWrapUpSheet> {
  final _note = TextEditingController();
  bool _canSave = false;
  bool _saving = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final body = _note.text.trim();
    if (body.isEmpty || _saving) return;
    setState(() => _saving = true);
    // The wrap-up note is an ordinary chat note: same table, same provider.
    await ref.read(chatRepositoryProvider).create(body);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = M3ETheme.of(context);
    final vm = ref.watch(todayViewModelProvider);
    final risks = ref.watch(streakRisksProvider);
    final risk = risks.isEmpty ? null : risks.first;

    final habits =
        ref.watch(activeHabitsProvider).loggedValue ?? const <Habit>[];
    final now = widget.now ?? DateTime.now();
    final tomorrow = nextDay(now);
    final tomorrowKey = formatDate(tomorrow);
    final dueTomorrow = <Habit>[
      for (final habit in habits)
        if (habitIsDueOn(habit, tomorrow) &&
            !ref
                .watch(
                  neutralDaysProvider((
                    start: habit.createdAt.toLocal(),
                    habitUuid: habit.uuid,
                    routineUuid: habit.routineUuid,
                  )),
                )
                .contains(tomorrowKey))
          habit,
    ]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final firstTomorrow = dueTomorrow.isEmpty ? null : dueTomorrow.first;

    // showAdaptive already titles the side sheet on wide windows; on compact
    // the bottom sheet has no header, so the body carries the title itself.
    final wide = isWideSheet(context);

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        SpringEntrance(
          index: 0,
          rise: 12,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!wide) ...[
                Text(
                  l10n.wrapUpTitle,
                  style: theme.typography.emphasized.headlineSmall,
                ),
                const SizedBox(height: 12),
              ],
              Text(
                vm.total == 0
                    ? l10n.todayClearDay
                    : l10n.wrapUpSummary(vm.done, vm.total),
                style: theme.typography.emphasized.titleMedium,
              ),
              if (risk != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.tertiaryContainer,
                    borderRadius: BorderRadius.circular(AppShape.panel),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        M3EIcons.local_fire_department,
                        size: 20,
                        color: theme.colorScheme.onTertiaryContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.wrapUpStreakRisk(risk.name, risk.currentStreak),
                          style: theme.typography.baseline.bodyMedium.copyWith(
                            color: theme.colorScheme.onTertiaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              M3ETextField(
                key: const ValueKey('wrap-up-note'),
                controller: _note,
                label: l10n.wrapUpNoteHint,
                minLines: 1,
                maxLines: 3,
                maxLength: kMaxChatNoteLength,
                showCounter: false,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (value) =>
                    setState(() => _canSave = value.trim().isNotEmpty),
              ),
              const SizedBox(height: 16),
              Text(
                l10n.wrapUpTomorrow,
                style: theme.typography.emphasized.titleSmall.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                l10n.wrapUpTomorrowCount(dueTomorrow.length),
                style: theme.typography.baseline.bodyMedium,
              ),
              if (firstTomorrow != null) ...[
                const SizedBox(height: 2),
                Text(
                  l10n.wrapUpTomorrowFirst(firstTomorrow.name),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.baseline.bodyMedium.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  M3EButton(
                    style: M3EButtonStyle.text,
                    onPressed: _saving
                        ? null
                        : () => Navigator.of(context).pop(),
                    label: Text(l10n.wrapUpDismiss),
                  ),
                  M3EButton(
                    key: const ValueKey('wrap-up-save'),
                    onPressed: _canSave && !_saving ? _save : null,
                    label: Text(l10n.wrapUpSave),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
