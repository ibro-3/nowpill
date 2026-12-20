package app.nowpill

import android.appwidget.AppWidgetManager
import android.content.Context
import android.widget.RemoteViews

/**
 * NowPill score widget (v3): today's completion percentage, the raw done/total,
 * the strongest habit's Habit Score, and the headline streak. Tap opens Today.
 *
 * Data comes from the same JSON snapshot as the other widgets (pushed by the
 * Flutter [WidgetSnapshotController]); this provider only renders.
 */
class NowPillScoreWidgetProvider : NowPillWidgetProviderBase() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val snapshot = NowPillWidgetProvider.readSnapshot(context)
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, buildViews(context, snapshot, id))
        }
    }

    companion object {
        fun buildViews(
            context: Context,
            s: NowPillWidgetProvider.Snapshot,
            appWidgetId: Int
        ): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.nowpill_score_widget)
            val config = WidgetConfigStore.get(context, appWidgetId)
            val palette = WidgetConfigStore.palette(context, config)
            views.setInt(
                R.id.widget_root,
                "setBackgroundResource",
                WidgetConfigStore.backgroundRes(config.opacity)
            )
            views.setTextColor(R.id.widget_score_title, palette.accent)
            views.setTextColor(R.id.widget_score_progress, palette.subtext)
            views.setTextColor(R.id.widget_score_percent, palette.text)
            views.setTextColor(R.id.widget_score_label, palette.subtext)
            views.setTextColor(R.id.widget_score_strength, palette.subtext)
            views.setTextColor(R.id.widget_score_streak, palette.streak)
            val percent = if (s.total <= 0) 0 else s.done * 100 / s.total
            views.setTextViewText(R.id.widget_score_percent, "$percent%")
            views.setTextViewText(
                R.id.widget_score_label,
                if (s.allDone && s.total > 0) context.getString(R.string.widget_all_done)
                else context.getString(R.string.widget_score_today)
            )
            views.setTextViewText(R.id.widget_score_progress, "${s.done}/${s.total}")
            views.setTextViewText(
                R.id.widget_score_strength,
                if (s.topScoreHabitName.isNotEmpty())
                    context.getString(R.string.widget_score_strength, s.topScore, s.topScoreHabitName)
                else context.getString(R.string.widget_no_streak)
            )
            views.setTextViewText(
                R.id.widget_score_streak,
                if (s.topStreak > 0 && s.topHabitName.isNotEmpty())
                    context.getString(R.string.widget_streak, s.topStreak, s.topHabitName)
                else context.getString(R.string.widget_no_streak)
            )
            views.setOnClickPendingIntent(
                R.id.widget_root, NowPillWidgetProvider.openAppPendingIntent(context)
            )
            NowPillWidgetProvider.applyStaleState(
                views, context, s,
                intArrayOf(
                    R.id.widget_score_progress,
                    R.id.widget_score_percent,
                    R.id.widget_score_label,
                    R.id.widget_score_strength,
                    R.id.widget_score_streak
                )
            )
            return views
        }
    }
}
