package app.nowpill

import android.app.AlarmManager
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import java.time.LocalDate
import java.time.ZoneId

/**
 * Keeps the home-screen widgets honest while the app is closed.
 *
 * The Flutter side pushes a snapshot on every data change, but nothing runs at
 * midnight: the widgets would keep showing yesterday's numbers as if they were
 * live. This alarm fires just after local midnight, re-renders every provider
 * from the cached snapshot (which then renders as stale) and reschedules
 * itself. It is deliberately inexact (setAndAllowWhileIdle, no exact-alarm
 * permission) and only wakes once per day.
 *
 * Date/time/boot broadcasts are best-effort triggers under doze; the alarm is
 * the dependable one.
 */
object WidgetRefresh {
    const val ACTION_REFRESH = "app.nowpill.widget.REFRESH"
    private const val REQUEST_CODE = 77

    private val providerClasses = listOf(
        NowPillWidgetProvider::class.java,
        NowPillHabitsWidgetProvider::class.java,
        NowPillScoreWidgetProvider::class.java,
        NowPillHeatmapWidgetProvider::class.java,
        NowPillRoutineWidgetProvider::class.java
    )

    /**
     * Whether any NowPill widget instance exists. The midnight alarm is one
     * shared PendingIntent, so cancelling it from one provider's onDisabled
     * must not kill it for the others.
     */
    fun hasAnyWidget(context: Context): Boolean {
        val manager = android.appwidget.AppWidgetManager.getInstance(context)
        return providerClasses.any { clazz ->
            manager.getAppWidgetIds(android.content.ComponentName(context, clazz))
                .isNotEmpty()
        }
    }

    private fun pending(context: Context) = android.app.PendingIntent.getBroadcast(
        context,
        REQUEST_CODE,
        Intent(context, WidgetRefreshReceiver::class.java).setAction(ACTION_REFRESH),
        android.app.PendingIntent.FLAG_UPDATE_CURRENT or
            android.app.PendingIntent.FLAG_IMMUTABLE
    )

    /** Schedules the next post-midnight refresh. Idempotent. */
    fun schedule(context: Context) {
        if (!hasAnyWidget(context)) {
            // Nothing to refresh: do not keep waking the app once a day.
            cancel(context)
            return
        }
        val alarm = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val zone = ZoneId.systemDefault()
        val next = LocalDate.now(zone).plusDays(1).atStartOfDay(zone).plusMinutes(1)
        try {
            alarm.setAndAllowWhileIdle(
                AlarmManager.RTC_WAKEUP,
                next.toInstant().toEpochMilli(),
                pending(context)
            )
        } catch (_: SecurityException) {
            // No alarm permission: widgets fall back to the update period.
        }
    }

    fun cancel(context: Context) {
        val alarm = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        alarm.cancel(pending(context))
    }
}

/**
 * Shared provider base: every NowPill widget keeps the midnight alarm alive
 * on placement/update and drops it when the last instance is removed.
 */
abstract class NowPillWidgetProviderBase : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == AppWidgetManager.ACTION_APPWIDGET_UPDATE) {
            WidgetRefresh.schedule(context)
        }
    }

    override fun onDisabled(context: Context) {
        super.onDisabled(context)
        // Shared alarm: only drop it when no widget of any provider remains.
        if (!WidgetRefresh.hasAnyWidget(context)) WidgetRefresh.cancel(context)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        for (id in appWidgetIds) WidgetConfigStore.delete(context, id)
    }

    override fun onRestored(
        context: Context,
        oldWidgetIds: IntArray,
        newWidgetIds: IntArray
    ) {
        super.onRestored(context, oldWidgetIds, newWidgetIds)
        WidgetConfigStore.remap(context, oldWidgetIds, newWidgetIds)
    }
}

/** Fires at midnight (and on date/time/boot changes) and re-renders widgets. */
class WidgetRefreshReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        NowPillWidgetProvider.refreshAll(context)
        WidgetRefresh.schedule(context)
    }
}
