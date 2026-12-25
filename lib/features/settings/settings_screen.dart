import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/app_format.dart';
import '../../core/l10n/locale_week_start.dart';
import '../../core/layout/app_breakpoints.dart';
import '../../core/layout/two_pane.dart';
import '../../core/motion/motion_scheme_provider.dart';
import '../../core/platform/logged_async_value.dart';
import '../../core/router/app_router.dart';
import '../../core/settings/app_settings.dart';
import '../../core/settings/app_settings_provider.dart';
import '../../core/theme/app_surfaces.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/app_option_picker.dart';
import '../../core/widgets/connected_choice_group.dart';
import '../../data/backup/auto_backup_service.dart';
import '../../data/db/app_database.dart';
import '../../data/export/backup_service.dart';
import '../../data/export/csv_import_service.dart';
import '../../data/export/daylio_import_service.dart';
import '../../data/export/export_service.dart';
import '../../data/notifications/notification_permission_service.dart';
import '../../data/repositories/daily_notes_repository.dart';
import '../../data/repositories/providers.dart';
import '../../data/sync/device_identity.dart';
import '../../data/sync/sync_coordinator.dart';
import '../../data/sync/sync_folder.dart';
import '../../data/sync/sync_providers.dart';
import '../../data/updates/update_coordinator.dart';
import '../../domain/csv_table.dart';
import '../../domain/date_utils.dart';
import '../../domain/enums.dart';
import '../../domain/habit_importers.dart';
import '../../features/habits/habit_providers.dart';
import '../../l10n/generated/app_localizations.dart';
import 'diagnostics_card.dart';
import 'help_sheet.dart';
import 'privacy_card.dart';
import 'routines_card.dart';
import 'settings_shared.dart';
import 'update_card.dart';
import 'vacation_editor_sheet.dart';
import 'whats_new_sheet.dart';

/// App preferences: appearance, motion, reminders, notifications, data
/// backup/restore, and about.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({this.initialSection, super.key});

  /// Deep-linked settings category (`/settings/:section`). The matching
  /// header is scrolled into view on the first frame.
  final String? initialSection;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _busy = false;
  NotificationPermissionStatus? _permission;
  bool? _canExact;
  String? _activeSection;
  final _scrollController = ScrollController();

  /// Stable ids for the headers, in display order. Also used to validate the
  /// deep-link parameter so an unknown section never produces a blank pane.
  static const sections = <String>[
    'appearance',
    'motion',
    'reminders',
    'dailyRitual',
    'routines',
    'vacation',
    'notifications',
    'privacy',
    'data',
    'sync',
    'about',
    'updates',
    'diagnostics',
  ];
  final _sectionKeys = {for (final id in sections) id: GlobalKey()};

  @override
  void initState() {
    super.initState();
    _loadPermission();
    _loadExactAlarmStatus();
    final initial = widget.initialSection;
    if (initial != null && _sectionKeys.containsKey(initial)) {
      _activeSection = initial;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _showSection(initial),
      );
    }
    // Announce a new app version once. Deferred to the first frame so a
    // navigator exists; the sheet itself is dismissible and never blocking.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!ref.read(whatsNewAutoShowProvider)) return;
      WhatsNewSheet.maybeShow(context);
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _showSection(String id) {
    final context = _sectionKeys[id]?.currentContext;
    if (context == null) return;
    setState(() => _activeSection = id);
    Scrollable.ensureVisible(
      context,
      duration: MotionScope.of(context).reduced
          ? Duration.zero
          : const Duration(milliseconds: 300),
      alignment: 0,
    );
  }

  static String sectionTitle(AppLocalizations l10n, String id) => switch (id) {
    'appearance' => l10n.settingsAppearance,
    'motion' => l10n.settingsMotion,
    'reminders' => l10n.settingsRemindersWeek,
    'dailyRitual' => l10n.settingsDailyRitual,
    'routines' => l10n.settingsRoutines,
    'vacation' => l10n.settingsVacation,
    'notifications' => l10n.settingsNotifications,
    'privacy' => l10n.settingsPrivacy,
    'data' => l10n.settingsData,
    'sync' => l10n.settingsSync,
    'about' => l10n.settingsAbout,
    'updates' => l10n.settingsUpdates,
    'diagnostics' => l10n.diagnostics,
    _ => l10n.settings,
  };

  Future<void> _loadPermission() async {
    final status = await ref
        .read(notificationPermissionServiceProvider)
        .status();
    if (mounted) setState(() => _permission = status);
  }

  Future<void> _loadExactAlarmStatus() async {
    final can = await ref
        .read(notificationPermissionServiceProvider)
        .canScheduleExactAlarms();
    if (mounted) setState(() => _canExact = can);
  }

  /// iOS priming: explain why reminders need notification access before
  /// triggering the one-shot system prompt (denials are hard to recover from
  /// on iOS). Returns true when the user opted in.
  Future<bool> _showIosPriming() async {
    final l10n = AppLocalizations.of(context);
    final agreed = await M3EDialog.show<bool>(
      context,
      dialog: M3EDialog(
        title: l10n.iosPrimingTitle,
        content: Text(l10n.iosPrimingBody),
        actions: [
          M3EButton(
            key: const ValueKey('ios-priming-cancel'),
            style: M3EButtonStyle.text,
            onPressed: () => Navigator.of(context).pop(false),
            label: Text(l10n.notNow),
          ),
          M3EButton(
            key: const ValueKey('ios-priming-continue'),
            style: M3EButtonStyle.text,
            onPressed: () => Navigator.of(context).pop(true),
            label: Text(l10n.continueLabel),
          ),
        ],
      ),
    );
    return agreed == true;
  }

  Future<void> _requestPermission() async {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      if (!await _showIosPriming()) return;
      if (!mounted) return;
    }
    final status = await ref
        .read(notificationPermissionServiceProvider)
        .request();
    if (mounted) setState(() => _permission = status);
  }

  /// Android 12+ exact-alarm special access: opens the system settings
  /// screen, then refreshes status when the user returns.
  Future<void> _requestExactAlarms() async {
    final granted = await ref
        .read(notificationPermissionServiceProvider)
        .requestExactAlarmsPermission();
    if (mounted) setState(() => _canExact = granted);
    await ref.read(reminderCoordinatorProvider).rescheduleAll();
  }

  Future<void> _sendTestNotification() async {
    final service = ref.read(notificationServiceProvider);
    final l10n = AppLocalizations.of(context);
    final ok = await service.showNow(
      id: 0,
      title: l10n.appName,
      body: l10n.testReminderBody,
    );
    if (!mounted) return;
    M3ESnackbar.show(
      context,
      message: ok ? l10n.testNotificationSent : l10n.testNotificationFailed,
    );
  }

  /// Human-readable scope summary for a vacation card.
  String _scopeSummary(VacationPeriod period, List<VacationScope> scopes) {
    final routines =
        ref.read(allRoutinesProvider).loggedValue ?? const <Routine>[];
    final habits =
        ref.read(activeHabitsProvider).loggedValue ?? const <Habit>[];
    final names = <String>[];
    for (final scope in scopes) {
      if (scope.periodUuid != period.uuid) continue;
      if (scope.targetKind == VacationTargetKind.routine) {
        final routine = routines.cast<Routine?>().firstWhere(
          (r) => r?.uuid == scope.targetUuid,
          orElse: () => null,
        );
        if (routine != null) names.add(routine.name);
      } else {
        final habit = habits.cast<Habit?>().firstWhere(
          (h) => h?.uuid == scope.targetUuid,
          orElse: () => null,
        );
        if (habit != null) names.add(habit.name);
      }
    }
    return names.join(', ');
  }

  Future<void> _pickDefaultReminder() async {
    final settings = ref.read(currentSettingsProvider);
    final minutes = settings.defaultReminderMinutes;
    final picked = await M3ETimePicker.show(
      context,
      initialTime: M3ETime(
        hour: minutes == null ? 9 : minutes ~/ 60,
        minute: minutes == null ? 0 : minutes % 60,
      ),
    );
    if (picked == null) return;
    ref
        .read(appSettingsProvider.notifier)
        .setDefaultReminderMinutes(picked.hour * 60 + picked.minute);
  }

  Future<void> _export() async {
    if (_busy) return;
    setState(() => _busy = true);
    ExportOutcome outcome;
    try {
      final backup = await ref.read(backupServiceProvider.future);
      outcome = await backup.exportToFile();
    } catch (_) {
      outcome = ExportOutcome.failed;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final l10n = AppLocalizations.of(context);
    final message = switch (outcome) {
      ExportOutcome.shared => l10n.backupExported,
      ExportOutcome.cancelled => l10n.exportCancelled,
      ExportOutcome.failed => l10n.exportFailed,
    };
    M3ESnackbar.show(context, message: message);
  }

  /// Opens the platform folder picker and persists the chosen sync folder.
  Future<void> _chooseSyncFolder() async {
    final l10n = AppLocalizations.of(context);
    try {
      final folder = await pickSyncFolder();
      if (folder == null || !mounted) return;
      if (!await folder.isAccessible()) {
        if (mounted) {
          M3ESnackbar.show(context, message: l10n.syncFolderFailed);
        }
        return;
      }
      ref.read(appSettingsProvider.notifier).setSyncFolderHandle(folder.handle);
      if (mounted) {
        M3ESnackbar.show(context, message: l10n.syncFolderSet);
      }
    } catch (_) {
      if (mounted) {
        M3ESnackbar.show(context, message: l10n.syncFolderFailed);
      }
    }
  }

  Future<void> _exportCsv() async {
    if (_busy) return;
    setState(() => _busy = true);
    ExportOutcome outcome;
    try {
      final backup = await ref.read(backupServiceProvider.future);
      outcome = await backup.exportCsvToFile();
    } catch (_) {
      outcome = ExportOutcome.failed;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final l10n = AppLocalizations.of(context);
    final message = switch (outcome) {
      ExportOutcome.shared => l10n.backupExported,
      ExportOutcome.cancelled => l10n.exportCancelled,
      ExportOutcome.failed => l10n.exportFailed,
    };
    M3ESnackbar.show(context, message: message);
  }

  /// Imports a NowPill long-format or Loop wide-format CSV: habits are
  /// created or reused by name and missing check-ins are added (never a
  /// replace-all, unlike the JSON backup restore above).
  Future<void> _importCsv() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final backup = await ref.read(backupServiceProvider.future);
      final content = await backup.pickCsvFile();
      if (content == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      // Auto-detect the source format; unknown files keep the failure path.
      final HabitImportFormat format;
      try {
        format = detectHabitImportFormat(content);
      } on FormatException {
        if (mounted) {
          setState(() => _busy = false);
          M3ESnackbar.show(
            context,
            message: AppLocalizations.of(context).csvImportFailed,
          );
        }
        return;
      }

      final List<CsvImportRow> checkinRows;
      final int daylioCount;
      try {
        switch (format) {
          case HabitImportFormat.nowpillLong:
          case HabitImportFormat.loopWide:
            checkinRows = parseHabitCsv(content);
            daylioCount = 0;
          case HabitImportFormat.habitifyCsv:
            checkinRows = parseHabitifyCsv(content);
            daylioCount = 0;
          case HabitImportFormat.habitKitJson:
            checkinRows = parseHabitKitJson(content);
            daylioCount = 0;
          case HabitImportFormat.daylioCsv:
            checkinRows = const [];
            daylioCount = parseDaylioCsv(content).length;
        }
      } on FormatException {
        if (mounted) {
          setState(() => _busy = false);
          M3ESnackbar.show(
            context,
            message: AppLocalizations.of(context).csvImportFailed,
          );
        }
        return;
      }

      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      final confirmed = await M3EDialog.show<bool>(
        context,
        dialog: M3EDialog(
          title: l10n.importCsv,
          content: Text(
            format == HabitImportFormat.daylioCsv
                ? l10n.daylioImportConfirm(daylioCount)
                : l10n.csvImportConfirm(checkinRows.length),
          ),
          actions: [
            M3EButton(
              key: const ValueKey('csv-import-cancel'),
              style: M3EButtonStyle.text,
              onPressed: () => Navigator.of(context).pop(false),
              label: Text(l10n.cancel),
            ),
            M3EButton(
              key: const ValueKey('csv-import-confirm'),
              style: M3EButtonStyle.text,
              onPressed: () => Navigator.of(context).pop(true),
              label: Text(l10n.import),
            ),
          ],
        ),
      );
      if (confirmed != true) {
        if (mounted) setState(() => _busy = false);
        return;
      }

      final String message;
      if (format == HabitImportFormat.daylioCsv) {
        final result = await DaylioImportService(
          ref.read(dailyNotesRepositoryProvider),
        ).importDaylio(content);
        message = l10n.daylioImported(result.entriesImported);
      } else {
        final result = await CsvImportService(ref.read(habitRepositoryProvider))
            .importRows(checkinRows);
        message = l10n.csvImported(result.checkinsAdded, result.habitsCreated);
      }
      if (!mounted) return;
      setState(() => _busy = false);
      M3ESnackbar.show(context, message: message);
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        M3ESnackbar.show(
          context,
          message: AppLocalizations.of(context).csvImportFailed,
        );
      }
    }
  }

  Future<void> _import() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final backup = await ref.read(backupServiceProvider.future);
      final picked = await backup.pickBackupFile();
      if (picked == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      final ExportEnvelope envelope;
      try {
        envelope = backup.validateBytes(picked.name, picked.bytes);
      } on ImportFormatException catch (e) {
        if (mounted) {
          setState(() => _busy = false);
          M3ESnackbar.show(
            context,
            message: AppLocalizations.of(context).invalidBackup(e.message),
          );
        }
        return;
      }
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      final confirmed = await M3EDialog.show<bool>(
        context,
        dialog: M3EDialog(
          title: l10n.replaceDataTitle,
          content: Text(
            l10n.replaceDataBody(
              envelope.habits.length,
              envelope.checkins.length,
            ),
          ),
          actions: [
            M3EButton(
              key: const ValueKey('import-cancel'),
              style: M3EButtonStyle.text,
              onPressed: () => Navigator.of(context).pop(false),
              label: Text(l10n.cancel),
            ),
            M3EButton(
              key: const ValueKey('import-confirm'),
              style: M3EButtonStyle.text,
              onPressed: () => Navigator.of(context).pop(true),
              label: Text(l10n.replace),
            ),
          ],
        ),
      );
      if (confirmed != true) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      await backup.restoreBytes(picked.name, picked.bytes);
      if (!mounted) return;
      setState(() => _busy = false);
      M3ESnackbar.show(
        context,
        message: AppLocalizations.of(context).backupRestored,
      );
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        M3ESnackbar.show(
          context,
          message: AppLocalizations.of(context).importFailed,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(currentSettingsProvider);
    final notifier = ref.read(appSettingsProvider.notifier);
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final version = ref.watch(packageInfoProvider).value?.version ?? '0.0.0';
    final vacations =
        ref.watch(vacationPeriodsProvider).loggedValue ??
        const <VacationPeriod>[];
    final scopes =
        ref.watch(vacationScopesProvider).loggedValue ??
        const <VacationScope>[];

    return Scaffold(
      appBar: M3EAppBar.top(
        titleText: l10n.settings,
        leading: AppIconButton(
          variant: M3EIconButtonVariant.standard,
          icon: const Icon(M3EIcons.arrow_back),
          tooltip: l10n.back,
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(AppRoutes.today);
            }
          },
        ),
      ),
      body: Builder(
        builder: (context) {
          final content = ListView(
            controller: _scrollController,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            children: [
              _SectionHeader(
                key: _sectionKeys['appearance'],
                title: l10n.settingsAppearance,
                theme: theme,
              ),
              const SizedBox(height: 8),
              SettingsCard(
                theme: theme,
                child: M3EList(
                  itemCount: 3,
                  // The row is the only semantics node: M3EListItem excludes
                  // its children, so the switch's state has to live here.
                  semanticLabelBuilder: (index) => switch (index) {
                    0 =>
                      '${l10n.settingsTheme}, '
                          '${_themeLabel(l10n, settings.themeMode)}',
                    1 =>
                      '${l10n.dynamicColor}, '
                          '${settings.dynamicColor ? l10n.a11yOn : l10n.a11yOff}',
                    _ =>
                      '${l10n.settingsLanguage}, '
                          '${_languageLabel(l10n, settings.localeCode)}',
                  },
                  // Inside M3EList taps are mediated by the list, not the row.
                  onTap: (index) async {
                    switch (index) {
                      case 0:
                        final picked = await showAppOptionPicker<AppThemeMode>(
                          context,
                          title: l10n.settingsTheme,
                          options: AppThemeMode.values,
                          selected: settings.themeMode,
                          labelOf: (mode) => _themeLabel(l10n, mode),
                        );
                        if (picked != null) {
                          notifier.setThemeMode(picked);
                        }
                      case 1:
                        notifier.setDynamicColor(!settings.dynamicColor);
                      default:
                        final picked = await showAppOptionPicker<String>(
                          context,
                          title: l10n.settingsLanguage,
                          options: const ['system', 'en', 'es', 'pt', 'ar'],
                          selected: settings.localeCode ?? 'system',
                          labelOf: (code) => code == 'system'
                              ? l10n.languageSystem
                              : _languageLabel(l10n, code),
                        );
                        if (picked != null) {
                          notifier.setLocaleCode(
                            picked == 'system' ? null : picked,
                          );
                        }
                    }
                  },
                  itemBuilder: (context, index) => switch (index) {
                    0 => M3EListItem(
                      headline: l10n.settingsTheme,
                      trailingText: _themeLabel(l10n, settings.themeMode),
                      trailing: const Icon(M3EIcons.chevron_right),
                    ),
                    1 => M3EListItem(
                      headline: l10n.dynamicColor,
                      supportingText: l10n.dynamicColorDesc,
                      trailing: M3ESwitch(
                        value: settings.dynamicColor,
                        onChanged: notifier.setDynamicColor,
                      ),
                    ),
                    _ => M3EListItem(
                      headline: l10n.settingsLanguage,
                      trailingText: _languageLabel(l10n, settings.localeCode),
                      trailing: const Icon(M3EIcons.chevron_right),
                    ),
                  },
                ),
              ),
              const SizedBox(height: 24),
              _SectionHeader(
                key: _sectionKeys['motion'],
                title: l10n.settingsMotion,
                theme: theme,
              ),
              const SizedBox(height: 8),
              SettingsCard(
                theme: theme,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.animationStyle,
                      style: theme.typography.baseline.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.motionDesc,
                      style: theme.typography.baseline.bodySmall.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ConnectedChoiceGroup<AppMotionMode>(
                      values: AppMotionMode.values,
                      labels: [l10n.motionExpressive, l10n.motionStandard],
                      icons: const [
                        M3EIcons.animation,
                        M3EIcons.motion_photos_auto,
                      ],
                      selected: settings.motionMode,
                      onChanged: notifier.setMotionMode,
                    ),
                    const SizedBox(height: 20),
                    // Haptics sit under Motion as a sibling preference, but
                    // stay independent of it (a separate sense).
                    SettingsSwitchRow(
                      theme: theme,
                      title: l10n.hapticsTitle,
                      subtitle: l10n.hapticsDesc,
                      value: settings.hapticsEnabled,
                      onChanged: notifier.setHapticsEnabled,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              _SectionHeader(
                key: _sectionKeys['reminders'],
                title: l10n.settingsRemindersWeek,
                theme: theme,
              ),
              const SizedBox(height: 8),
              SettingsCard(
                theme: theme,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.defaultReminderTime,
                      style: theme.typography.baseline.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.defaultReminderDesc,
                      style: theme.typography.baseline.bodySmall.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: M3EButton.icon(
                            onPressed: _pickDefaultReminder,
                            style: M3EButtonStyle.tonal,
                            icon: const Icon(M3EIcons.notifications),
                            label: Text(
                              settings.defaultReminderMinutes == null
                                  ? l10n.setDefaultValue
                                  : _formatMinutes(
                                      settings.defaultReminderMinutes!,
                                    ),
                            ),
                          ),
                        ),
                        if (settings.defaultReminderMinutes != null) ...[
                          const SizedBox(width: 8),
                          AppIconButton(
                            variant: M3EIconButtonVariant.standard,
                            icon: const Icon(M3EIcons.close),
                            tooltip: l10n.clearDefaultReminder,
                            onPressed: () =>
                                notifier.setDefaultReminderMinutes(null),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 20),
                    SettingsSwitchRow(
                      theme: theme,
                      title: l10n.weekStartsMonday,
                      subtitle: l10n.weekStartDesc,
                      value:
                          firstWeekdayOf(
                            context,
                            weekStartsOnMonday: settings.weekStartsOnMonday,
                          ) ==
                          DateTime.monday,
                      onChanged: notifier.setWeekStartsOnMonday,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              _SectionHeader(
                key: _sectionKeys['dailyRitual'],
                title: l10n.settingsDailyRitual,
                theme: theme,
              ),
              const SizedBox(height: 8),
              SettingsCard(
                theme: theme,
                child: SettingsSwitchRow(
                  theme: theme,
                  title: l10n.wrapUpTitle,
                  subtitle: l10n.wrapUpEnabledDesc,
                  value: settings.wrapUpEnabled,
                  onChanged: notifier.setWrapUpEnabled,
                ),
              ),
              const SizedBox(height: 24),
              _SectionHeader(
                key: _sectionKeys['routines'],
                title: l10n.settingsRoutines,
                theme: theme,
              ),
              const SizedBox(height: 8),
              RoutinesCard(theme: theme),
              const SizedBox(height: 24),
              _SectionHeader(
                key: _sectionKeys['vacation'],
                title: l10n.settingsVacation,
                theme: theme,
              ),
              const SizedBox(height: 8),
              SettingsCard(
                theme: theme,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l10n.vacationDescription,
                      style: theme.typography.baseline.bodySmall.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (vacations.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          l10n.vacationEmpty,
                          style: theme.typography.baseline.bodyMedium,
                        ),
                      ),
                    for (final period in vacations)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          children: [
                            Icon(
                              M3EIcons.beach_access,
                              size: 18,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    l10n.vacationPeriod(
                                      formatDate(parseDate(period.startDate)),
                                      formatDate(parseDate(period.endDate)),
                                    ),
                                    style: theme.typography.baseline.bodyMedium,
                                  ),
                                  Text(
                                    period.allHabits
                                        ? l10n.vacationSummaryAll
                                        : l10n.vacationSummarySome(
                                            _scopeSummary(period, scopes),
                                          ),
                                    style: theme.typography.baseline.bodySmall
                                        .copyWith(
                                          color: theme
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            AppIconButton(
                              variant: M3EIconButtonVariant.standard,
                              icon: const Icon(M3EIcons.edit),
                              tooltip: l10n.vacationEdit,
                              key: ValueKey('vacation-edit-${period.id}'),
                              onPressed: () async {
                                final saved = await showVacationEditor(
                                  context,
                                  period: period,
                                  scopes: scopes
                                      .where((s) => s.periodUuid == period.uuid)
                                      .toList(),
                                );
                                if (saved == true && context.mounted) {
                                  M3ESnackbar.show(
                                    context,
                                    message: l10n.vacationSaved,
                                  );
                                }
                              },
                            ),
                            AppIconButton(
                              variant: M3EIconButtonVariant.standard,
                              icon: const Icon(M3EIcons.delete_outline),
                              tooltip: l10n.delete,
                              key: ValueKey('vacation-delete-${period.id}'),
                              onPressed: () => ref
                                  .read(habitRepositoryProvider)
                                  .deleteVacation(period.id),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: M3EButton.icon(
                        key: const ValueKey('vacation-save'),
                        style: M3EButtonStyle.tonal,
                        icon: const Icon(M3EIcons.add),
                        label: Text(l10n.vacationAdd),
                        onPressed: () async {
                          final saved = await showVacationEditor(context);
                          if (saved == true && context.mounted) {
                            M3ESnackbar.show(
                              context,
                              message: l10n.vacationSaved,
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              _SectionHeader(
                key: _sectionKeys['notifications'],
                title: l10n.settingsNotifications,
                theme: theme,
              ),
              const SizedBox(height: 8),
              SettingsCard(
                theme: theme,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _NotificationStatusRow(
                      theme: theme,
                      status: _permission,
                      onRequest: _requestPermission,
                    ),
                    if (defaultTargetPlatform == TargetPlatform.android &&
                        _canExact != null) ...[
                      const SizedBox(height: 12),
                      _ExactAlarmRow(
                        theme: theme,
                        canExact: _canExact!,
                        onRequest: _requestExactAlarms,
                      ),
                    ],
                    const SizedBox(height: 12),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: M3EButton.icon(
                        onPressed: _sendTestNotification,
                        style: M3EButtonStyle.tonal,
                        icon: const Icon(M3EIcons.notifications_active),
                        label: Text(l10n.sendTestNotification),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              _SectionHeader(
                key: _sectionKeys['privacy'],
                title: l10n.settingsPrivacy,
                theme: theme,
              ),
              const SizedBox(height: 8),
              SettingsCard(
                theme: theme,
                child: PrivacyCard(theme: theme),
              ),
              const SizedBox(height: 24),
              _SectionHeader(
                key: _sectionKeys['data'],
                title: l10n.settingsData,
                theme: theme,
              ),
              const SizedBox(height: 8),
              SettingsCard(
                theme: theme,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.backupRestore,
                      style: theme.typography.baseline.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.backupDesc,
                      style: theme.typography.baseline.bodySmall.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    // Let each button size to its label instead of splitting the
                    // row into equal halves — at narrow widths or large text the
                    // halves ellipsized "Change folder" into unreadable fragments.
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        M3EButton.icon(
                          onPressed: _busy ? null : _export,
                          style: M3EButtonStyle.tonal,
                          icon: const Icon(M3EIcons.upload),
                          label: Text(l10n.export),
                        ),
                        M3EButton.icon(
                          onPressed: _busy ? null : _import,
                          style: M3EButtonStyle.outlined,
                          icon: const Icon(M3EIcons.download),
                          label: Text(l10n.import),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        M3EButton.icon(
                          onPressed: _busy ? null : _exportCsv,
                          style: M3EButtonStyle.tonal,
                          icon: const Icon(M3EIcons.table_chart),
                          label: Text(l10n.exportCsv),
                        ),
                        M3EButton.icon(
                          onPressed: _busy ? null : _importCsv,
                          style: M3EButtonStyle.outlined,
                          icon: const Icon(M3EIcons.upload_file),
                          label: Text(l10n.importCsv),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _AutoBackupList(theme: theme, busy: _busy),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              _SectionHeader(
                key: _sectionKeys['sync'],
                title: l10n.settingsSync,
                theme: theme,
              ),
              const SizedBox(height: 8),
              _SyncCard(
                theme: theme,
                settings: settings,
                onChooseFolder: _chooseSyncFolder,
              ),
              const SizedBox(height: 24),
              _SectionHeader(
                key: _sectionKeys['about'],
                title: l10n.settingsAbout,
                theme: theme,
              ),
              const SizedBox(height: 8),
              SettingsCard(
                theme: theme,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        M3EShapeContainer(
                          kind: M3EShapeKind.cookie9Sided,
                          width: 48,
                          height: 48,
                          color: theme.colorScheme.primaryContainer,
                          child: Icon(
                            M3EIcons.medication,
                            size: 24,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.appName,
                                style: theme.typography.emphasized.titleMedium,
                              ),
                              Text(
                                l10n.aboutVersion(version),
                                style: theme.typography.baseline.bodySmall
                                    .copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    M3EList(
                      itemCount: 2,
                      // Embedded list rows dispatch taps through the list, not
                      // the item (M3E's grouped-list pattern).
                      onTap: (index) {
                        if (index == 0) {
                          HelpSheet.show(context);
                        } else {
                          WhatsNewSheet.show(context);
                        }
                      },
                      itemBuilder: (context, index) => index == 0
                          ? M3EListItem(
                              key: const ValueKey('settings-help'),
                              headline: l10n.helpTitle,
                              supportingText: l10n.helpSubtitle,
                              leading: const Icon(M3EIcons.help_outline),
                              trailing: const Icon(M3EIcons.chevron_right),
                            )
                          : M3EListItem(
                              key: const ValueKey('settings-whats-new'),
                              headline: l10n.whatsNewTitle,
                              supportingText: l10n.whatsNewSubtitle,
                              leading: const Icon(M3EIcons.auto_awesome),
                              trailing: const Icon(M3EIcons.chevron_right),
                            ),
                    ),
                    const SizedBox(height: 12),
                    M3EButton.icon(
                      key: const ValueKey('onboarding-replay'),
                      style: M3EButtonStyle.tonal,
                      icon: const Icon(M3EIcons.autorenew),
                      label: Text(l10n.onboardingReplay),
                      onPressed: () {
                        notifier.setOnboardingComplete(false);
                        context.go(AppRoutes.onboarding);
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _SectionHeader(
                key: _sectionKeys['updates'],
                title: l10n.settingsUpdates,
                theme: theme,
              ),
              const SizedBox(height: 8),
              const UpdateCard(),
              const SizedBox(height: 24),
              _SectionHeader(
                key: _sectionKeys['diagnostics'],
                title: l10n.diagnostics,
                theme: theme,
              ),
              const SizedBox(height: 8),
              SettingsCard(
                theme: theme,
                child: DiagnosticsCard(theme: theme),
              ),
              const SizedBox(height: 32),
            ],
          );
          return LayoutBuilder(
            builder: (context, constraints) {
              if (AppBreakpoints.ofWidth(constraints.maxWidth) ==
                  AppWindowSize.compact) {
                return content;
              }
              return AppTwoPane(
                // M3 allows two panes at medium for low-density settings, but
                // Medium panes are 50/50; only the expanded+ navigation pane
                // is narrowed below M3's 360/412dp content defaults.
                allowMedium: true,
                wideListExtent: 260,
                resizable: true,
                resizeLabel: l10n.a11yResizePanes,
                list: _SettingsCategoryList(
                  l10n: l10n,
                  activeSection: _activeSection,
                  onSelected: _showSection,
                ),
                detail: content,
              );
            },
          );
        },
      ),
    );
  }

  String _formatMinutes(int minutes) => AppFormat.timeOfDay(context, minutes);
}

/// Leading navigation pane for Settings on medium-and-wider windows.
///
/// It scrolls the single settings detail list to the chosen header rather than
/// duplicating the form: M3's list–detail guidance applies to settings, and
/// keeping one form means no state can drift between two layouts.
class _SettingsCategoryList extends StatelessWidget {
  const _SettingsCategoryList({
    required this.l10n,
    required this.activeSection,
    required this.onSelected,
  });

  final AppLocalizations l10n;
  final String? activeSection;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = M3ETheme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(color: scheme.surfaceContainerLow),
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        children: [
          for (final id in _SettingsScreenState.sections)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: SizedBox(
                height: 48,
                child: M3EButton(
                  style: activeSection == id
                      ? M3EButtonStyle.tonal
                      : M3EButtonStyle.text,
                  size: M3EButtonSize.custom(height: 48, hPadding: 12),
                  shape: M3EButtonShape.square,
                  onPressed: () => onSelected(id),
                  label: Text(
                    _SettingsScreenState.sectionTitle(l10n, id),
                    softWrap: true,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NotificationStatusRow extends StatelessWidget {
  const _NotificationStatusRow({
    required this.theme,
    required this.status,
    required this.onRequest,
  });

  final M3EThemeData theme;
  final NotificationPermissionStatus? status;
  final VoidCallback onRequest;

  @override
  Widget build(BuildContext context) {
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final (label, color, showRequest) = switch (status) {
      NotificationPermissionStatus.granted => (
        l10n.notifEnabled,
        scheme.primary,
        false,
      ),
      NotificationPermissionStatus.denied => (
        l10n.notifDisabled,
        scheme.error,
        true,
      ),
      NotificationPermissionStatus.notRequired => (
        l10n.notifNotRequired,
        scheme.onSurfaceVariant,
        false,
      ),
      _ => (l10n.notifChecking, scheme.onSurfaceVariant, false),
    };

    return Row(
      children: [
        Icon(M3EIcons.notifications_active, size: 20, color: color),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: theme.typography.baseline.bodyMedium.copyWith(
              color: scheme.onSurface,
            ),
          ),
        ),
        if (showRequest) ...[
          const SizedBox(width: 12),
          M3EButton(
            style: M3EButtonStyle.tonal,
            onPressed: onRequest,
            label: Text(l10n.enable),
          ),
        ],
      ],
    );
  }
}

/// Android 12+ exact-alarm special access status. When not granted, reminders
/// still fire but the OS may batch/delay them; the action opens the system
/// "Alarms & reminders" settings screen.
class _ExactAlarmRow extends StatelessWidget {
  const _ExactAlarmRow({
    required this.theme,
    required this.canExact,
    required this.onRequest,
  });

  final M3EThemeData theme;
  final bool canExact;
  final VoidCallback onRequest;

  @override
  Widget build(BuildContext context) {
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    return Row(
      children: [
        Icon(
          M3EIcons.access_alarm,
          size: 20,
          color: canExact ? scheme.primary : scheme.onSurfaceVariant,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            canExact ? l10n.exactAlarmsOn : l10n.exactAlarmsOff,
            style: theme.typography.baseline.bodyMedium.copyWith(
              color: scheme.onSurface,
            ),
          ),
        ),
        if (!canExact) ...[
          const SizedBox(width: 12),
          M3EButton(
            style: M3EButtonStyle.tonal,
            onPressed: onRequest,
            label: Text(l10n.allow),
          ),
        ],
      ],
    );
  }
}

/// Lists the rotating daily snapshots with an explicit restore action.
/// Restoring reuses the replace-all confirm flow; nothing is auto-restored.
class _AutoBackupList extends ConsumerStatefulWidget {
  const _AutoBackupList({required this.theme, required this.busy});

  final M3EThemeData theme;
  final bool busy;

  @override
  ConsumerState<_AutoBackupList> createState() => _AutoBackupListState();
}

class _AutoBackupListState extends ConsumerState<_AutoBackupList> {
  List<File>? _backups;
  AutoBackupSummary? _summary;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final service = await ref.read(autoBackupServiceProvider.future);
      final files = service.listBackups();
      final summary = await service.summary();
      if (mounted) {
        setState(() {
          _backups = files;
          _summary = summary;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _backups = const [];
          _summary = const AutoBackupSummary();
        });
      }
    }
  }

  Future<void> _runNow() async {
    final l10n = AppLocalizations.of(context);
    setState(() => _running = true);
    File? file;
    try {
      final service = await ref.read(autoBackupServiceProvider.future);
      file = await service.runNow();
    } catch (_) {
      file = null;
    }
    await _load();
    if (!mounted) return;
    setState(() => _running = false);
    M3ESnackbar.show(
      context,
      message: file == null ? l10n.backupNowFailed : l10n.backupNowDone,
    );
  }

  /// Compact file size for the health row (B / KB / MB).
  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    return '${(kb / 1024).toStringAsFixed(1)} MB';
  }

  String _dateLabel(File file) {
    final name = file.uri.pathSegments.last;
    // nowpill-auto-YYYY-MM-DD.zip (or legacy .json) → YYYY-MM-DD
    const start = AutoBackupService.prefix.length;
    if (name.length >= start + 10) {
      return name.substring(start, start + 10);
    }
    return name;
  }

  Future<void> _restore(File file) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await M3EDialog.show<bool>(
      context,
      dialog: M3EDialog(
        title: l10n.autoBackupRestoreTitle,
        content: Text(l10n.autoBackupRestoreBody(_dateLabel(file))),
        actions: [
          M3EButton(
            key: const ValueKey('auto-backup-cancel'),
            style: M3EButtonStyle.text,
            onPressed: () => Navigator.of(context).pop(false),
            label: Text(l10n.cancel),
          ),
          M3EButton(
            key: const ValueKey('auto-backup-confirm'),
            style: M3EButtonStyle.text,
            onPressed: () => Navigator.of(context).pop(true),
            label: Text(l10n.replace),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final service = await ref.read(autoBackupServiceProvider.future);
      final backup = await ref.read(backupServiceProvider.future);
      final name = file.uri.pathSegments.last;
      await backup.restoreBytes(name, service.readBackup(file));
      if (mounted) {
        M3ESnackbar.show(context, message: l10n.autoBackupRestored);
      }
    } catch (_) {
      if (mounted) {
        M3ESnackbar.show(context, message: l10n.autoBackupFailed);
      }
    }
  }

  String _summaryLine(AppLocalizations l10n, AutoBackupSummary? summary) {
    if (summary == null || !summary.hasBackup) return l10n.backupNever;
    final latest = summary.latest!;
    int days;
    try {
      days = DateTime.now().difference(latest.lastModifiedSync()).inDays;
    } catch (_) {
      days = 0;
    }
    return '${l10n.backupLast(days)} · '
        '${l10n.backupSize(_formatBytes(summary.totalBytes))} · '
        '${l10n.backupCount(summary.count)}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = widget.theme;
    final backups = _backups;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.autoBackups, style: theme.typography.baseline.titleMedium),
        const SizedBox(height: 4),
        Text(
          l10n.autoBackupsDesc,
          style: theme.typography.baseline.bodySmall.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        Builder(
          builder: (context) {
            final l10n = AppLocalizations.of(context);
            final summaryText = Text(
              _summaryLine(l10n, _summary),
              key: const ValueKey('backup-health'),
              style: theme.typography.baseline.bodySmall.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            );
            final action = M3EButton(
              key: const ValueKey('backup-now'),
              style: M3EButtonStyle.text,
              onPressed: widget.busy || _running ? null : _runNow,
              label: Text(l10n.backupNow),
            );
            // At large text scales the summary and its action no longer fit
            // on one line; stack them instead of overflowing.
            if (MediaQuery.textScalerOf(context).scale(1) > 1.3) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        M3EIcons.backup,
                        size: 18,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: summaryText),
                    ],
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: action,
                  ),
                ],
              );
            }
            return Row(
              children: [
                Icon(
                  M3EIcons.backup,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(child: summaryText),
                action,
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        if (backups == null)
          const SizedBox.shrink()
        else if (backups.isEmpty)
          Text(
            l10n.autoBackupsEmpty,
            style: theme.typography.baseline.bodySmall.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          )
        else
          // Newest first for display.
          for (final file in backups.reversed)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Icon(
                    M3EIcons.history,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _dateLabel(file),
                      style: theme.typography.baseline.bodyMedium,
                    ),
                  ),
                  M3EButton(
                    key: ValueKey('auto-backup-restore-${_dateLabel(file)}'),
                    style: M3EButtonStyle.text,
                    onPressed: widget.busy ? null : () => _restore(file),
                    label: Text(l10n.autoBackupRestore),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.theme, super.key});

  final String title;
  final M3EThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 4, bottom: 8),
      child: Row(
        children: [
          ExcludeSemantics(
            child: Container(
              width: 6,
              height: 18,
              decoration: BoxDecoration(
                color: theme.colorScheme.primary,
                borderRadius: BorderRadius.circular(AppShape.xsmall),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: theme.typography.emphasized.titleMedium.copyWith(
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Folder-sync controls: enable toggle, folder picker, live status, manual
/// sync, and this device's identity.
class _SyncCard extends ConsumerWidget {
  const _SyncCard({
    required this.theme,
    required this.settings,
    required this.onChooseFolder,
  });

  final M3EThemeData theme;
  final AppSettings settings;
  final Future<void> Function() onChooseFolder;

  bool get _supported => isSyncFolderSupported;

  String _statusText(
    BuildContext context,
    AppLocalizations l10n,
    SyncState state,
  ) {
    if (!settings.syncEnabled || settings.syncFolderHandle == null) {
      return l10n.syncStatusIdle;
    }
    return switch (state.status) {
      SyncStatus.idle => l10n.syncStatusIdle,
      SyncStatus.syncing => l10n.syncStatusSyncing,
      SyncStatus.ok => l10n.syncStatusOk(
        _formatTime(context, state.lastSyncAt),
      ),
      SyncStatus.folderUnavailable => l10n.syncStatusUnavailable,
      SyncStatus.failed => l10n.syncStatusFailed(state.lastError ?? '?'),
    };
  }

  String _formatTime(BuildContext context, DateTime? at) {
    if (at == null) return '—';
    final local = at.toLocal();
    return AppFormat.timeOfDay(context, local.hour * 60 + local.minute);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(syncStateProvider);
    final notifier = ref.read(appSettingsProvider.notifier);
    final folderLabel = settings.syncFolderHandle == null
        ? l10n.syncNoFolder
        : (syncFolderFromHandle(settings.syncFolderHandle!)?.displayName ??
              settings.syncFolderHandle!);

    return SettingsCard(
      theme: theme,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.syncTitle, style: theme.typography.baseline.titleMedium),
          const SizedBox(height: 4),
          Text(
            l10n.syncDesc,
            style: theme.typography.baseline.bodySmall.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          if (!_supported)
            Text(
              l10n.syncUnsupported,
              style: theme.typography.baseline.bodySmall.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          else ...[
            SettingsSwitchRow(
              theme: theme,
              title: l10n.syncEnable,
              subtitle: folderLabel,
              value: settings.syncEnabled && settings.syncFolderHandle != null,
              onChanged: (on) {
                if (on && settings.syncFolderHandle == null) {
                  // Enabling without a folder goes straight to the picker.
                  onChooseFolder().then((_) {
                    final handle = ref
                        .read(appSettingsProvider)
                        .value
                        ?.syncFolderHandle;
                    if (handle != null) notifier.setSyncEnabled(true);
                  });
                } else {
                  notifier.setSyncEnabled(on);
                }
              },
            ),
            const SizedBox(height: 12),
            // Natural-width buttons wrap to a second line when needed, so the
            // folder label is never squeezed into an ellipsis.
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                M3EButton.icon(
                  onPressed: onChooseFolder,
                  style: M3EButtonStyle.outlined,
                  icon: const Icon(M3EIcons.folder),
                  label: Text(
                    settings.syncFolderHandle == null
                        ? l10n.syncChooseFolder
                        : l10n.syncChangeFolder,
                  ),
                ),
                M3EButton.icon(
                  onPressed:
                      settings.syncEnabled && settings.syncFolderHandle != null
                      ? () => ref.read(syncCoordinatorProvider).syncNow()
                      : null,
                  style: M3EButtonStyle.tonal,
                  icon: const Icon(M3EIcons.sync),
                  label: Text(l10n.syncNow),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              _statusText(context, l10n, state),
              key: const ValueKey('sync-status'),
              style: theme.typography.baseline.bodySmall.copyWith(
                color:
                    state.status == SyncStatus.failed ||
                        state.status == SyncStatus.folderUnavailable
                    ? theme.colorScheme.error
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.syncDeviceId(bootDeviceId),
              style: theme.typography.baseline.bodySmall.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

String _themeLabel(AppLocalizations l10n, AppThemeMode mode) => switch (mode) {
  AppThemeMode.system => l10n.themeSystem,
  AppThemeMode.light => l10n.themeLight,
  AppThemeMode.dark => l10n.themeDark,
};

String _languageLabel(AppLocalizations l10n, String? code) => switch (code) {
  'en' => l10n.languageEnglish,
  'es' => l10n.languageSpanish,
  'pt' => l10n.languagePortuguese,
  'ar' => l10n.languageArabic,
  _ => l10n.languageSystem,
};
