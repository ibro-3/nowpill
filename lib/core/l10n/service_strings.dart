import 'package:flutter/widgets.dart';

import '../../l10n/generated/app_localizations.dart';

/// English fallback for [ServiceStrings.stackNudgeBody], used before the UI
/// has published a locale (e.g. in a background isolate).
String _stackNudgeBodyEn(String anchorName, String habitName) =>
    '$anchorName is done. Time for $habitName.';

/// User-facing strings needed by services that have no [BuildContext]
/// (notification scheduling, background isolates, file pickers).
///
/// [ServiceStringsHost] refreshes [current] whenever the locale changes;
/// services read the snapshot at schedule/pick time. The English defaults are
/// the fallback for a background isolate that starts before the UI runs.
class ServiceStrings {
  const ServiceStrings({
    required this.channelName,
    required this.channelDescription,
    required this.done,
    required this.snooze10,
    required this.snooze60,
    required this.openApp,
    required this.title,
    required this.timerTitle,
    required this.timerPause,
    required this.stackNudgeTitle,
    required this.stackNudgeBody,
    required this.saveBackup,
    required this.pickBackup,
    required this.shareBackup,
    required this.pickSyncFolder,
    required this.folderFallback,
  });

  static ServiceStrings current = const ServiceStrings(
    channelName: 'Reminders',
    channelDescription: 'Habit reminders scheduled by NowPill.',
    done: 'Done',
    snooze10: 'Snooze 10 min',
    snooze60: 'Snooze 1 hour',
    openApp: 'Open NowPill',
    title: 'NowPill reminder',
    timerTitle: 'Focus timer',
    timerPause: 'Pause timer',
    stackNudgeTitle: 'Next in your stack',
    stackNudgeBody: _stackNudgeBodyEn,
    saveBackup: 'Save NowPill backup',
    pickBackup: 'Choose a NowPill backup',
    shareBackup: 'NowPill backup',
    pickSyncFolder: 'Choose the NowPill sync folder',
    folderFallback: 'Folder',
  );

  final String channelName;
  final String channelDescription;
  final String done;
  final String snooze10;
  final String snooze60;
  final String openApp;
  final String title;
  final String timerTitle;
  final String timerPause;
  final String stackNudgeTitle;
  final String Function(String anchorName, String habitName) stackNudgeBody;
  final String saveBackup;
  final String pickBackup;
  final String shareBackup;
  final String pickSyncFolder;
  final String folderFallback;

  static void updateFrom(AppLocalizations l10n) {
    current = ServiceStrings(
      channelName: l10n.reminderChannelName,
      channelDescription: l10n.reminderChannelDescription,
      done: l10n.notificationDone,
      snooze10: l10n.snooze10,
      snooze60: l10n.snooze60,
      openApp: l10n.notificationOpen,
      title: l10n.notificationTitle,
      timerTitle: l10n.timerTitle,
      timerPause: l10n.timerPause,
      stackNudgeTitle: l10n.stackNudgeTitle,
      stackNudgeBody: l10n.stackNudgeBody,
      saveBackup: l10n.backupSaveLabel,
      pickBackup: l10n.backupPickLabel,
      shareBackup: l10n.backupShareSubject,
      pickSyncFolder: l10n.syncFolderPickerLabel,
      folderFallback: l10n.syncFolderFallback,
    );
  }
}

/// Publishes the active locale's service strings to the snapshot above.
class ServiceStringsHost extends StatefulWidget {
  const ServiceStringsHost({required this.child, super.key});

  final Widget child;

  @override
  State<ServiceStringsHost> createState() => _ServiceStringsHostState();
}

class _ServiceStringsHostState extends State<ServiceStringsHost> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ServiceStrings.updateFrom(AppLocalizations.of(context));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
