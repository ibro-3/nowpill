import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import '../../data/notifications/reminder_coordinator.dart';
import '../../data/repositories/providers.dart';
import '../../data/repositories/undo_delete.dart';
import '../../l10n/generated/app_localizations.dart';

/// Presents a delete confirmation snackbar whose Undo action restores the
/// full snapshot (including cascaded rows and their sync tombstones).
void showDeleteUndo(
  BuildContext context,
  WidgetRef ref,
  UndoSnapshot? snapshot,
) {
  if (snapshot == null || !context.mounted) return;
  final l10n = AppLocalizations.of(context);
  M3ESnackbar.show(
    context,
    message: l10n.undoDeleted,
    actionLabel: l10n.undo,
    // Actionable snackbars don't auto-dismiss unless a duration is given.
    duration: const Duration(seconds: 8),
    onAction: () async {
      final db = ref.read(appDatabaseProvider);
      try {
        await restoreDeleted(db, snapshot);
        refreshDatabaseStreams(db);
      } catch (_) {
        // Guarded: a failed undo leaves the deletion intact.
      }
    },
  );
}

/// Presents a "skipped" confirmation whose Undo reverses an explicit habit
/// skip for a day. [onUndo] runs the repository unskip; failures are guarded
/// (a failed undo leaves the skip intact) like the delete variant.
void showSkipUndo(
  BuildContext context,
  WidgetRef ref, {
  required String habitName,
  required Future<void> Function() onUndo,
}) {
  if (!context.mounted) return;
  final l10n = AppLocalizations.of(context);
  M3ESnackbar.show(
    context,
    message: l10n.habitSkipped(habitName),
    actionLabel: l10n.undo,
    duration: const Duration(seconds: 8),
    onAction: () async {
      try {
        await onUndo();
        refreshDatabaseStreams(ref.read(appDatabaseProvider));
      } catch (_) {
        // Guarded: a failed undo leaves the skip intact.
      }
    },
  );
}

/// Same affordance for a multi-select delete. Restores every captured row in
/// one action so the user doesn't have to undo each item separately.
void showBulkDeleteUndo(
  BuildContext context,
  WidgetRef ref,
  List<UndoSnapshot> snapshots,
) {
  if (snapshots.isEmpty || !context.mounted) return;
  final l10n = AppLocalizations.of(context);
  M3ESnackbar.show(
    context,
    message: l10n.undoDeleted,
    actionLabel: l10n.undo,
    duration: const Duration(seconds: 8),
    onAction: () async {
      final db = ref.read(appDatabaseProvider);
      try {
        for (final snapshot in snapshots) {
          await restoreDeleted(db, snapshot);
        }
        refreshDatabaseStreams(db);
      } catch (_) {
        // Guarded: a partial restore leaves the remaining rows deleted.
      }
    },
  );
}
