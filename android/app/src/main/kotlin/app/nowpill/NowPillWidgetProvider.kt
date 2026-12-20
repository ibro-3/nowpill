package app.nowpill

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.view.View
import android.widget.RemoteViews
import androidx.core.content.ContextCompat
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import org.json.JSONObject

/**
 * NowPill summary home-screen widget: today's progress (done/total), a
 * progress bar, the top habit streak, and (v0.4) a one-tap check-in button
 * for the next undone habit. Tapping the body opens the app on Today.
 *
 * The Flutter side pushes a JSON snapshot via the `app.nowpill/widget`
 * MethodChannel (see MainActivity); widget check-in taps come back through
 * [WidgetActionReceiver]. Both paths persist the snapshot and re-render
 * every instance of all widget providers.
 *
 * A snapshot describes one calendar day (`dateKey`). After midnight, or when
 * a pre-v4 snapshot arrives without a day, the widget keeps the last numbers
 * but dims them and shows an "as of" caption instead of pretending to be live.
 */
class NowPillWidgetProvider : NowPillWidgetProviderBase() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val snapshot = readSnapshot(context)
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, buildViews(context, snapshot, id))
        }
    }

    /** Short widget: drop the streak line and the check row. */
    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: android.os.Bundle
    ) {
        val minHeight = newOptions.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
        val views = buildViews(context, readSnapshot(context), appWidgetId)
        if (minHeight in 1 until 130) {
            views.setViewVisibility(R.id.widget_streak, View.GONE)
            views.setViewVisibility(R.id.widget_check_row, View.GONE)
        }
        appWidgetManager.updateAppWidget(appWidgetId, views)
    }

    companion object {
        private const val PREFS = "nowpill_widget"
        private const val KEY_SNAPSHOT = "snapshot"

        /** Persists the snapshot JSON and refreshes all widget instances. */
        fun updateFromJson(context: Context, json: String) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit()
                .putString(KEY_SNAPSHOT, json)
                .apply()
            refreshAll(context)
        }

        /** Re-renders every instance of every widget provider from prefs. */
        fun refreshAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val snapshot = readSnapshot(context)

            fun refreshOf(clazz: Class<out AppWidgetProvider>, build: (Int) -> RemoteViews) {
                for (id in manager.getAppWidgetIds(ComponentName(context, clazz))) {
                    manager.updateAppWidget(id, build(id))
                }
            }

            refreshOf(NowPillWidgetProvider::class.java) { id ->
                buildViews(context, snapshot, id)
            }
            refreshOf(NowPillScoreWidgetProvider::class.java) { id ->
                NowPillScoreWidgetProvider.buildViews(context, snapshot, id)
            }
            refreshOf(NowPillHeatmapWidgetProvider::class.java) { id ->
                NowPillHeatmapWidgetProvider.buildViews(context, snapshot, id)
            }
            refreshOf(NowPillHabitsWidgetProvider::class.java) { id ->
                NowPillHabitsWidgetProvider.buildViews(context, snapshot, id)
            }
            refreshOf(NowPillRoutineWidgetProvider::class.java) { id ->
                NowPillRoutineWidgetProvider.buildViews(context, snapshot, id)
            }

            val habitIds = manager.getAppWidgetIds(
                ComponentName(context, NowPillHabitsWidgetProvider::class.java)
            )
            if (habitIds.isNotEmpty()) {
                manager.notifyAppWidgetViewDataChanged(habitIds, R.id.habits_list)
            }
            val routineIds = manager.getAppWidgetIds(
                ComponentName(context, NowPillRoutineWidgetProvider::class.java)
            )
            if (routineIds.isNotEmpty()) {
                manager.notifyAppWidgetViewDataChanged(routineIds, R.id.routine_list)
            }
        }

        /** PendingIntent that opens the app on Today (shared by every widget). */
        fun openAppPendingIntent(context: Context): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                data = android.net.Uri.parse("nowpill://today")
            }
            return PendingIntent.getActivity(
                context,
                0,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        fun readSnapshot(context: Context): Snapshot {
            val json = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .getString(KEY_SNAPSHOT, null)
            return parse(json)
        }

        fun parse(json: String?): Snapshot {
            if (json.isNullOrEmpty()) return Snapshot()
            return try {
                val o = JSONObject(json)
                val habits = mutableListOf<HabitRow>()
                o.optJSONArray("habits")?.let { arr ->
                    for (i in 0 until arr.length()) {
                        val h = arr.optJSONObject(i) ?: continue
                        habits.add(
                            HabitRow(
                                id = h.optInt("id", -1),
                                name = h.optString("name", ""),
                                done = h.optBoolean("done", false),
                                color = h.optInt("color", 0xFF2DD4A8.toInt()),
                                amount = if (h.isNull("amount")) null else h.optDouble("amount"),
                                target = if (h.isNull("target")) null else h.optDouble("target"),
                                routineId = if (h.isNull("routineId")) null else h.optInt("routineId")
                            )
                        )
                    }
                }
                val recentDays = mutableListOf<DayRow>()
                o.optJSONArray("recentDays")?.let { arr ->
                    for (i in 0 until arr.length()) {
                        val d = arr.optJSONObject(i) ?: continue
                        recentDays.add(
                            DayRow(
                                date = d.optString("date", ""),
                                done = d.optInt("done", 0),
                                total = d.optInt("total", 0)
                            )
                        )
                    }
                }
                val routines = mutableListOf<RoutineRow>()
                o.optJSONArray("routines")?.let { arr ->
                    for (i in 0 until arr.length()) {
                        val r = arr.optJSONObject(i) ?: continue
                        routines.add(
                            RoutineRow(
                                id = r.optInt("id", -1),
                                name = r.optString("name", ""),
                                color = r.optInt("color", 0xFF2DD4A8.toInt()),
                                remaining = r.optInt("remaining", 0),
                                total = r.optInt("total", 0)
                            )
                        )
                    }
                }
                Snapshot(
                    done = o.optInt("done", 0),
                    total = o.optInt("total", 0),
                    remaining = o.optInt("remaining", 0),
                    allDone = o.optBoolean("allDone", false),
                    topStreak = o.optInt("topStreak", 0),
                    topHabitName = o.optString("topHabitName", ""),
                    habits = habits,
                    recentDays = recentDays,
                    topScore = o.optInt("topScore", 0),
                    topScoreHabitName = o.optString("topScoreHabitName", ""),
                    dateKey = o.optString("dateKey", ""),
                    updatedAtMillis = o.optLong("updatedAtMillis", 0),
                    routines = routines
                )
            } catch (e: Exception) {
                Snapshot()
            }
        }

        fun buildViews(context: Context, s: Snapshot, appWidgetId: Int): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.nowpill_widget)
            val config = WidgetConfigStore.get(context, appWidgetId)
            val palette = WidgetConfigStore.palette(context, config)
            views.setInt(
                R.id.widget_root,
                "setBackgroundResource",
                WidgetConfigStore.backgroundRes(config.opacity)
            )
            views.setTextColor(R.id.widget_title, palette.accent)
            views.setTextColor(R.id.widget_progress, palette.text)
            views.setTextColor(R.id.widget_subtitle, palette.subtext)
            views.setTextColor(R.id.widget_streak, palette.streak)
            views.setTextColor(R.id.widget_check_button, palette.checkText)
            views.setTextViewText(R.id.widget_progress, "${s.done}/${s.total}")
            val subtitle = when {
                s.total == 0 -> context.getString(R.string.widget_clear_day)
                s.allDone -> context.getString(R.string.widget_all_done)
                else -> context.getString(R.string.widget_remaining, s.remaining)
            }
            views.setTextViewText(R.id.widget_subtitle, subtitle)
            views.setProgressBar(R.id.widget_bar, 100, percent(s), false)
            val streakText = if (s.topStreak > 0 && s.topHabitName.isNotEmpty()) {
                context.getString(R.string.widget_streak, s.topStreak, s.topHabitName)
            } else {
                context.getString(R.string.widget_no_streak)
            }
            views.setTextViewText(R.id.widget_streak, streakText)

            // v0.4: one-tap check-in for the next undone habit.
            val next = s.habits.firstOrNull { !it.done && it.id >= 0 }
            if (next != null) {
                views.setViewVisibility(R.id.widget_check_row, View.VISIBLE)
                views.setTextViewText(R.id.widget_check_name, next.name)
                views.setTextColor(R.id.widget_check_name, next.color)
                views.setOnClickPendingIntent(
                    R.id.widget_check_button,
                    // A stale snapshot must not write a check-in for a habit
                    // that may not even be due today: open the app instead.
                    if (isStale(s)) openAppPendingIntent(context)
                    else WidgetActionReceiver.checkPendingIntent(context, next.id)
                )
            } else {
                views.setViewVisibility(R.id.widget_check_row, View.GONE)
            }

            views.setOnClickPendingIntent(
                R.id.widget_root, openAppPendingIntent(context)
            )
            applyStaleState(
                views, context, s,
                intArrayOf(
                    R.id.widget_progress,
                    R.id.widget_subtitle,
                    R.id.widget_streak,
                    R.id.widget_check_name
                )
            )
            return views
        }

        private fun percent(s: Snapshot): Int =
            if (s.total <= 0) 0 else (s.done * 100 / s.total)

        /** 60%-alpha version of [color]: stale data must not look live. */
        fun dim(color: Int): Int = Color.argb(
            (Color.alpha(color) * 0.6f).toInt(),
            Color.red(color),
            Color.green(color),
            Color.blue(color)
        )

        /** True when the snapshot describes a day before today. */
        fun isStale(s: Snapshot): Boolean =
            s.dateKey.isNotEmpty() && s.dateKey != LocalDate.now().toString()

        private fun timeOf(millis: Long): String = Instant.ofEpochMilli(millis)
            .atZone(ZoneId.systemDefault())
            .format(DateTimeFormatter.ofPattern("HH:mm", Locale.getDefault()))

        /**
         * Dims the data-bearing text of a widget and fills the shared
         * `widget_stale` caption (every layout uses the same caption id).
         * A missing day (pre-v4 snapshot) gets an honest "open to refresh"
         * caption without dimming, and never an epoch timestamp.
         */
        fun applyStaleState(
            views: RemoteViews,
            context: Context,
            s: Snapshot,
            dimIds: IntArray
        ) {
            val stale = isStale(s)
            val unknown = s.dateKey.isEmpty()
            if (!stale && !unknown) {
                views.setViewVisibility(R.id.widget_stale, View.GONE)
                return
            }
            views.setViewVisibility(R.id.widget_stale, View.VISIBLE)
            val caption = if (unknown || s.updatedAtMillis <= 0) {
                context.getString(R.string.widget_stale_unknown)
            } else {
                context.getString(R.string.widget_stale_caption, timeOf(s.updatedAtMillis))
            }
            views.setTextViewText(R.id.widget_stale, caption)
            val staleColor = ContextCompat.getColor(context, R.color.widget_stale_text)
            views.setTextColor(R.id.widget_stale, staleColor)
            if (!stale) return
            for (id in dimIds) views.setTextColor(id, staleColor)
        }
    }

    /** Parsed snapshot with safe defaults. */
    data class Snapshot(
        val done: Int = 0,
        val total: Int = 0,
        val remaining: Int = 0,
        val allDone: Boolean = false,
        val topStreak: Int = 0,
        val topHabitName: String = "",
        val habits: List<HabitRow> = emptyList(),
        val recentDays: List<DayRow> = emptyList(),
        val topScore: Int = 0,
        val topScoreHabitName: String = "",
        /** Local `yyyy-MM-dd` day this snapshot describes (v4). */
        val dateKey: String = "",
        /** When the snapshot was computed, UTC millis (v4). */
        val updatedAtMillis: Long = 0,
        /** Routine rows for the launcher widget (v4). */
        val routines: List<RoutineRow> = emptyList()
    )

    /** One day of the trailing heatmap window (v3). */
    data class DayRow(
        val date: String,
        val done: Int,
        val total: Int
    )

    /** One habit row in the snapshot (v2; routineId since v4). */
    data class HabitRow(
        val id: Int,
        val name: String,
        val done: Boolean,
        val color: Int,
        val amount: Double?,
        val target: Double?,
        val routineId: Int? = null
    )

    /** One routine row in the snapshot (v4). */
    data class RoutineRow(
        val id: Int,
        val name: String,
        val color: Int,
        val remaining: Int,
        val total: Int
    )
}