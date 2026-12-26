package app.nowpill

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Tasker-compatible automation entry point (P1-6a).
 *
 * External automation apps (Tasker, MacroDroid, …) send
 * `app.nowpill.action.CHECK_HABIT` with a `payload` extra (`check:<id>` or
 * `checkName:<name>`). This receiver never parses the payload and never
 * touches the database: it forwards to [WidgetActionReceiver], which owns
 * the live/headless engine routing and the widget refresh.
 *
 * Deliberately ungated (no `android:permission`): stock Tasker's Send
 * Intent has no permission field and Tasker cannot declare third-party
 * custom permissions, so any gate built that way would silently drop the
 * exact broadcasts the feature exists for — while a normal-level custom
 * permission deters no malicious sender anyway (auto-granted at install).
 * Safety instead comes from three layers: the prefix gate below, the Dart
 * parser (everything outside `check:`/`checkName:` is a no-op), and the
 * surface being check-in-only, idempotent and silent (no data returns).
 *
 * The prefix gate is load-bearing: [WidgetActionReceiver] also interprets
 * the special payloads `open` and `routine:<id>` by launching activities,
 * which belong to the app's own widgets. Forwarding those would let an
 * external sender open NowPill's UI, beyond the pinned check-in-only
 * contract, so only `check:` / `checkName:` payloads are forwarded.
 *
 * Fire-and-forget by design: no result is returned to the sender, matching
 * the widget-tap contract.
 */
class AutomationReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_CHECK_HABIT) return
        try {
            // The extra read lives inside the guard: a sender putting a
            // non-String under `payload` must not crash NowPill.
            val payload = intent.getStringExtra(EXTRA_PAYLOAD)
            if (payload.isNullOrEmpty()) return
            if (!payload.startsWith(CHECK_PREFIX) &&
                !payload.startsWith(CHECK_NAME_PREFIX)
            ) {
                return
            }
            context.sendBroadcast(
                Intent(context, WidgetActionReceiver::class.java).apply {
                    action = WidgetActionReceiver.ACTION_CHECK
                    putExtra(WidgetActionReceiver.EXTRA_PAYLOAD, payload)
                }
            )
        } catch (e: Exception) {
            // Guarded: neither a malformed extra nor a failed forward may
            // crash NowPill or the sender's process.
        }
    }

    companion object {
        const val ACTION_CHECK_HABIT = "app.nowpill.action.CHECK_HABIT"
        const val EXTRA_PAYLOAD = "payload"

        /** Payload prefixes matching the Dart grammar
         *  (`kWidgetActionCheck` / `kWidgetActionCheckName`). */
        private const val CHECK_PREFIX = "check:"
        private const val CHECK_NAME_PREFIX = "checkName:"
    }
}
