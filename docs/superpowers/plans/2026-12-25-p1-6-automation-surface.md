# P1-6a: Automation Surface (Tasker-style check-ins) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let external automation apps (Tasker, MacroDroid, …) check habits in silently through a permission-protected Android broadcast, addressed by habit name or id, reusing the existing widget-action engine path.

**Architecture:** A thin exported `AutomationReceiver` forwards the payload to the existing `WidgetActionReceiver` (live engine when the app is open, headless `widgetActionMain` engine otherwise). The Dart payload grammar gains `checkName:<name>` resolved against the database — the only new logic, and it is pure-Dart testable on Linux. No database access happens in Kotlin, matching the tile's design.

**Tech Stack:** Flutter/Dart 3.14+, Kotlin BroadcastReceiver, Android manifest permissions; no new dependencies.

**Spec:** `docs/competitor-gap-audit-2026-12-23.md` (P1-6) + `docs/superpowers/plans/2026-12-25-phase-2-roadmap.md`

**Scope decisions (recorded):**
- **iOS App Intents/Shortcuts fold into P0-2** (shipped iOS parity, already macOS-gated). App Intents must compile in the app target and cannot be verified on this host; splitting them out keeps this plan fully verifiable.
- **Read-only API/MCP server is a separate plan (P1-6b)**: it needs design decisions (server library, auth, exposure surface) and is an independent subsystem. Do not attempt it here.
- **Non-goal:** returning results to the sender. Broadcasts are fire-and-forget like the widget taps; a content-provider query API would be P1-6b territory.

## Global Constraints

- Flutter 3.50+ / Dart 3.14+; Android and iOS shipped platforms; no new dependencies.
- Pure Dart logic stays in `lib/data/widget/` or `lib/domain/` with unit tests; Kotlin and manifest changes are verified by `flutter build apk --debug` plus a recorded device QA checklist (this host has no emulator run in-plan).
- Habit data never leaves the device: the broadcast carries only a habit name or id; no network, no account.
- All user-visible strings in all four ARBs (`app_en`, `app_es`, `app_pt`, `app_ar`) with `@key` descriptions in `app_en.arb`; run `flutter gen-l10n`.
- Generated code (`*.g.dart`, l10n classes) is gitignored; regenerate with `dart run build_runner build` / `flutter gen-l10n`.
- The exported receiver only accepts the pinned payload grammar (`check:<id>`, `checkName:<name>`); it must never expose destructive or read operations.
- Name resolution is deterministic: case-insensitive exact match among non-archived habits; ties break by (`sortOrder`, `id`), lowest first.

## Review Focus

- A habit name containing a colon (`Read: deep work`) or surrounding spaces → parsed on the first colon only, trimmed, resolved or safely ignored (pinned by the Task 1 parse tests).
- Two active habits share a name → the deterministic tie-break picks one; no crash, no ambiguity error surfaced to the sender (Task 1).
- The only matching habit is archived → no check-in happens (Task 1).
- A broadcast from an app without `app.nowpill.permission.AUTOMATE`, or with the wrong action → not delivered, no crash in NowPill (Task 2 QA checklist).
- `checkName:` with an empty or unknown name → no-op, the headless engine returns null exactly like an unknown `check:` id (Task 1).
- Checking in an already-done habit twice → idempotent through the existing `checkIn` semantics (existing tests guard this; Task 1 adds the by-name variant).

---

### Task 1: Dart payload grammar + name-based check-in

**Files:**
- Modify: `lib/data/widget/widget_action_handler.dart` (parser record + `applyWidgetCheckInByName`)
- Modify: `lib/data/repositories/providers.dart:163-171` (foreground handler branch)
- Modify: `lib/data/widget/widget_action_native.dart:37-52` (headless handler branch)
- Test: `test/data/widget_action_test.dart` (extend)

**Interfaces:**
- Produces:
  - `({String action, int? habitId, String? habitName})? parseWidgetActionPayload(String? payload)` — `check:<id>` fills `habitId`; `checkName:<rest>` (split on the FIRST colon, trimmed) fills `habitName` when non-empty; anything else null. Existing `check:` behaviour and all current call-site field names are preserved (`action`, `habitId` becomes nullable).
  - `Future<WidgetSnapshot?> applyWidgetCheckInByName(AppDatabase db, String name)` — resolves per the pinned tie-break rule and delegates to `applyWidgetCheckIn`; null when nothing matches or anything fails (guarded, never throws).

- [ ] **Step 1: Write the failing tests**

Extend `test/data/widget_action_test.dart` (mirror its existing `createTestDatabase` + `HabitRepository` setup):

```dart
group('parseWidgetActionPayload checkName', () {
  test('parses checkName and splits on the first colon', () {
    final p = parseWidgetActionPayload('checkName:Read: deep work');
    expect(p?.action, 'check');
    expect(p?.habitId, isNull);
    expect(p?.habitName, 'Read: deep work');
  });
  test('trims whitespace and rejects empty names', () {
    expect(parseWidgetActionPayload('checkName:  Read  ')?.habitName, 'Read');
    expect(parseWidgetActionPayload('checkName:'), isNull);
    expect(parseWidgetActionPayload('checkName:   '), isNull);
  });
});

group('applyWidgetCheckInByName', () {
  test('checks in the unique case-insensitive match', () async {
    // create 'Read'; apply by 'read' → snapshot non-null, check-in exists
  });
  test('ignores archived habits and unknown names', () async {
    // archived-only match → null; unknown name → null
  });
  test('ambiguous names resolve by sortOrder then id', () async {
    // two active 'Read' habits, second has lower sortOrder → that one gets the check-in
  });
  test('re-applying by name is idempotent', () async {
    // apply by name twice → still exactly one check-in row for today
  });
});
```

Encode each test's exact assertions in the same style as the file's existing `applyWidgetCheckIn` group (create habits via `HabitRepository.create`, read check-ins via `getCheckins`).

- [ ] **Step 2: Run tests to verify they fail**

Run: `flutter test test/data/widget_action_test.dart`
Expected: FAIL; `checkName` parsing and `applyWidgetCheckInByName` missing.

- [ ] **Step 3: Implement**

- Widen the parser record to `({String action, int? habitId, String? habitName})`; keep the `check:` branch behaviour identical. For `checkName:`, use `payload.indexOf(':')` + `substring` (NOT `split(':')`), trim, reject empty.
- Add `applyWidgetCheckInByName`: `HabitRepository.getAll()`, filter `archivedAt == null` and case-insensitive exact name match, sort by `(sortOrder, id)`, first wins; delegate to `applyWidgetCheckIn`; whole body guarded like the existing function.
- Update both handlers (`providers.dart` foreground, `widget_action_native.dart` headless): `habitId != null` → existing path; else `habitName != null` → `applyWidgetCheckInByName`; else null. Keep the foreground `refreshDatabaseStreams(db)` call.

- [ ] **Step 4: Run tests to verify they pass**

Run: `flutter test test/data/widget_action_test.dart`
Expected: PASS (all existing + new tests).

- [ ] **Step 5: Commit**

```bash
git add lib/data/widget/widget_action_handler.dart lib/data/repositories/providers.dart lib/data/widget/widget_action_native.dart test/data/widget_action_test.dart
git commit -m "feat(automation): accept checkName payloads in the widget-action grammar"
```

---

### Task 2: Android automation receiver + manifest permission

**Files:**
- Create: `android/app/src/main/kotlin/app/nowpill/AutomationReceiver.kt`
- Modify: `android/app/src/main/AndroidManifest.xml`
- Test: build + recorded device QA (no Linux-runnable unit test for Kotlin)

**Interfaces:**
- Consumes: the payload grammar from Task 1 (Kotlin only forwards strings; it never parses them).
- Produces:
  - Custom permission `app.nowpill.permission.AUTOMATE` (protectionLevel `normal`).
  - Exported receiver `.AutomationReceiver` with intent-filter action `app.nowpill.action.CHECK_HABIT`, reading the string extra `payload`.

- [ ] **Step 1: Implement `AutomationReceiver`**

`onReceive`: read the `payload` extra; if null/empty return. Otherwise forward with
`context.sendBroadcast(Intent(context, WidgetActionReceiver::class.java).apply { action = WidgetActionReceiver.ACTION_CHECK; putExtra(WidgetActionReceiver.EXTRA_PAYLOAD, payload) })`.
No `goAsync`, no engine handling, no DB access — `WidgetActionReceiver` already owns the live/headless routing and widget refresh. Wrap in try/catch so a failed forward can never crash the sender's process.

- [ ] **Step 2: Manifest wiring**

At package scope declare:

```xml
<permission android:name="app.nowpill.permission.AUTOMATE"
    android:protectionLevel="normal"/>
```

Inside `<application>`:

```xml
<receiver
    android:name=".AutomationReceiver"
    android:exported="true"
    android:permission="app.nowpill.permission.AUTOMATE">
    <intent-filter>
        <action android:name="app.nowpill.action.CHECK_HABIT"/>
    </intent-filter>
</receiver>
```

Senders lacking the permission get a silent drop (system-level); NowPill never sees the broadcast.

- [ ] **Step 3: Build verification**

Run: `flutter build apk --debug`
Expected: BUILD SUCCESSFUL (manifest merges, Kotlin compiles).

- [ ] **Step 4: Record the device QA checklist**

Add to the PR description (device-gated, like the folder-sync plan):
1. Tasker (or any app declaring the permission) sends broadcast `app.nowpill.action.CHECK_HABIT` with extra `payload=checkName:<existing habit>` → habit checks in, widget refreshes, no UI opens.
2. Same with `payload=check:<id>` → identical behaviour.
3. App WITHOUT the permission sends the broadcast → nothing happens, NowPill does not crash.
4. Wrong action (`app.nowpill.action.NOPE`) → not delivered.
5. `payload=checkName:<unknown>` → no-op.

- [ ] **Step 5: Commit**

```bash
git add android/app/src/main/kotlin/app/nowpill/AutomationReceiver.kt android/app/src/main/AndroidManifest.xml
git commit -m "feat(automation): add Tasker-compatible check-in broadcast receiver"
```

---

### Task 3: Discoverability (README + help sheet)

**Files:**
- Modify: `README.md` (next to the "Quick actions (Android)" bullet)
- Modify: `lib/features/settings/help_sheet.dart` (one new entry)
- Modify: `lib/l10n/app_en.arb`, `app_es.arb`, `app_pt.arb`, `app_ar.arb`

**Interfaces:**
- Consumes: the broadcast contract from Task 2.
- Produces: ARB keys `helpAutomationTitle` / `helpAutomationBody` (en with `@` descriptions) and a `HelpSheet.entries` entry using `M3EIcons.robot_2` (fall back to `M3EIcons.settings_remote` if that icon is unavailable in the pinned material_3_expressive version — verify at implementation time).

- [ ] **Step 1: Add ARB keys in all four locales**

en title: `"Automations"`; en body (pin this copy): `"Tasker and similar apps can check habits in for you: send a broadcast named app.nowpill.action.CHECK_HABIT with a payload extra like checkName:Read or check:12. The automation app must declare the app.nowpill.permission.AUTOMATE permission. Nothing leaves your device."` — translate faithfully into es/pt/ar.

- [ ] **Step 2: Wire the help entry + README**

Append the entry to `HelpSheet.entries` (icon per Interfaces). In `README.md`, add a bullet next to Quick actions:

```markdown
- **Automation (Android)** — a permission-protected broadcast
  (`app.nowpill.action.CHECK_HABIT`, extra `payload` = `check:<id>` or
  `checkName:<name>`) checks habits in through the same headless engine as
  the widgets; automation apps declare `app.nowpill.permission.AUTOMATE`.
```

- [ ] **Step 3: Regenerate and verify**

Run: `flutter gen-l10n`, `flutter analyze`, `dart format --output=none --set-exit-if-changed lib test`, `flutter test`, `python3 tool/translation_report.py`.
Expected: analyze clean, format clean, all tests pass, translation report 0 real pending.

- [ ] **Step 4: Commit**

```bash
git add README.md lib/features/settings/help_sheet.dart lib/l10n
git commit -m "docs(automation): document the Tasker broadcast surface"
```

---

## Final verification

- [ ] `flutter analyze` clean; `dart format --set-exit-if-changed` clean.
- [ ] `flutter test` full suite passes.
- [ ] `flutter build apk --debug` succeeds.
- [ ] `python3 tool/translation_report.py` shows 0 real pending.
- [ ] Device QA checklist from Task 2 recorded in the PR.
