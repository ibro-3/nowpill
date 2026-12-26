package app.nowpill

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Tasker-compatible automation entry point (P1-6a).
 *
 * External automation apps (Tasker, MacroDroid, …) send
 * `app.nowpill.action.CHECK_HABIT` with a `payload` extra (`check:<id>` or
 * `checkName:<name>`); the system only delivers it to senders holding
 * `app.nowpill.permission.AUTOMATE`. This receiver never parses the payload
 * and never touches the database: it forwards to [WidgetActionReceiver],
 * which owns the live/headless engine routing and the widget refresh.
 *
 * Fire-and-forget by design: no result is returned to the sender, matching
 * the widget-tap contract.
 */
class AutomationReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_CHECK_HABIT) return
        val payload = intent.getStringExtra(EXTRA_PAYLOAD)
        if (payload.isNullOrEmpty()) return
        try {
            context.sendBroadcast(
                Intent(context, WidgetActionReceiver::class.java).apply {
                    action = WidgetActionReceiver.ACTION_CHECK
                    putExtra(WidgetActionReceiver.EXTRA_PAYLOAD, payload)
                }
            )
        } catch (e: Exception) {
            // Guarded: a failed forward must never crash the sender's process.
        }
    }

    companion object {
        const val ACTION_CHECK_HABIT = "app.nowpill.action.CHECK_HABIT"
        const val EXTRA_PAYLOAD = "payload"
    }
}
