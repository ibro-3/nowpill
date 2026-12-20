# NowPillWidget (iOS home-screen + lock-screen widget)

WidgetKit extension sources for the NowPill today widget (Phase 15) and its
lock-screen accessory families (v0.60). **Building and signing requires
macOS + Xcode** — this folder ships the Swift sources and integration steps;
the extension target is not auto-wired into the Xcode project from Linux.
Nothing here has been compiled or verified on this machine.

## Files
- `NowPillWidget.swift` — timeline provider + SwiftUI views. Reads the v4
  snapshot from the shared App Group `UserDefaults` and renders:
  - home screen (`systemMedium`): progress, streak, next-habit check button;
  - lock screen (`accessoryCircular`, iOS 16+): completion gauge;
  - lock screen (`accessoryRectangular`, iOS 16+): next habit + top streak.
- `CheckHabitIntent.swift` — iOS 17+ AppIntent for one-tap habit check-in from
  the widget, plus the shared-store write contract.

## Integration steps (on a Mac)
1. In Xcode, add a **Widget Extension** target named `NowPillWidget` to the
   Runner project. Replace the generated Swift file with `NowPillWidget.swift`
   and add `CheckHabitIntent.swift` to the same target.
2. Enable the **App Group** capability `group.app.nowpill` on **both** the
   Runner target and the NowPillWidget target.
3. The Flutter side already writes the snapshot into that App Group:
   `AppDelegate.swift` (Runner) handles the `app.nowpill/widget` MethodChannel
   by storing the JSON under `nowpill_widget_snapshot` and calling
   `WidgetCenter.shared.reloadTimelines(ofKind: "app.nowpill.today")`. Verify
   the entitlement from step 2, or the write silently lands nowhere.
4. Handle the `nowpill://today` deep link in Runner to open the Today tab.
5. **Interactive check-in (Phase 27):** implement
   `NowPillWidgetStore.checkInToday` in `CheckHabitIntent.swift`. The extension
   runs in its own process, so it must write the shared SQLite file directly
   (link sqlite3):
   - place `nowpill.sqlite` in the App Group container (or point the app's
     `resolveDatabasePath` there on iOS),
   - insert/update today's `habit_checkins` row for the habit id, carrying
     `uuid`, `habit_uuid`, `amount = target_amount` (full goal), and a fresh
     `updated_at` so file sync merges it correctly,
   - update the cached snapshot JSON (done/remaining/habits rows) and reload
     timelines. The Android path (`WidgetActionReceiver` + `widgetActionMain`)
     is fully implemented and emulator-verified; iOS ships as source.

## Snapshot contract (v4)
The JSON matches `WidgetSnapshot.toJson()` (Dart): `done`, `total`,
`remaining`, `allDone`, `topStreak`, `topHabitName`, `dateKey`,
`updatedAtMillis`, `topScore`, `topScoreHabitName`, plus:
- `habits` — `{id, name, done, color, amount, target, routineId}` rows,
- `recentDays` — `{date, done, total}` rows (35, oldest first),
- `routines` — `{id, name, color, remaining, total}` rows.

Every field is decoded with a default, so an older snapshot never crashes the
extension.
