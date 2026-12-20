package app.nowpill

import android.appwidget.AppWidgetManager
import android.content.Context
import android.graphics.Color
import android.widget.RemoteViews

/**
 * NowPill heatmap widget (v3): the trailing five weeks as a 5×7 grid, each cell
 * shaded by that day's completion. Tap opens Today.
 *
 * The grid is a fixed set of 35 cells in the layout (RemoteViews cannot build
 * dynamic grids without a collection service); ids are cell_0…cell_34 in
 * reading order, matching the snapshot's oldest-first day list.
 */
class NowPillHeatmapWidgetProvider : NowPillWidgetProviderBase() {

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

    /** Short widget: the grid speaks for itself, drop the title. */
    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: android.os.Bundle
    ) {
        val minHeight = newOptions.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
        val views = buildViews(context, NowPillWidgetProvider.readSnapshot(context), appWidgetId)
        if (minHeight in 1 until 130) {
            views.setViewVisibility(R.id.heatmap_title, android.view.View.GONE)
        }
        appWidgetManager.updateAppWidget(appWidgetId, views)
    }

    companion object {
        /** Neutral cell when nothing was due. */
        private const val EMPTY = 0x22808080

        val CELL_IDS = intArrayOf(
            R.id.cell_0, R.id.cell_1, R.id.cell_2, R.id.cell_3, R.id.cell_4,
            R.id.cell_5, R.id.cell_6, R.id.cell_7, R.id.cell_8, R.id.cell_9,
            R.id.cell_10, R.id.cell_11, R.id.cell_12, R.id.cell_13, R.id.cell_14,
            R.id.cell_15, R.id.cell_16, R.id.cell_17, R.id.cell_18, R.id.cell_19,
            R.id.cell_20, R.id.cell_21, R.id.cell_22, R.id.cell_23, R.id.cell_24,
            R.id.cell_25, R.id.cell_26, R.id.cell_27, R.id.cell_28, R.id.cell_29,
            R.id.cell_30, R.id.cell_31, R.id.cell_32, R.id.cell_33, R.id.cell_34
        )

        fun colorFor(done: Int, total: Int, accent: Int): Int {
            if (total <= 0) return EMPTY
            val fraction = done.toDouble() / total.toDouble()
            val alpha = (0.25 + 0.75 * fraction) * 255
            return Color.argb(
                alpha.toInt(), Color.red(accent), Color.green(accent), Color.blue(accent)
            )
        }

        fun buildViews(
            context: Context,
            s: NowPillWidgetProvider.Snapshot,
            appWidgetId: Int
        ): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.nowpill_heatmap_widget)
            val config = WidgetConfigStore.get(context, appWidgetId)
            val palette = WidgetConfigStore.palette(context, config)
            views.setInt(
                R.id.widget_root,
                "setBackgroundResource",
                WidgetConfigStore.backgroundRes(config.opacity)
            )
            views.setTextColor(R.id.heatmap_title, palette.accent)
            val days = s.recentDays
            val stale = NowPillWidgetProvider.isStale(s)
            for (i in CELL_IDS.indices) {
                val day = days.getOrNull(i)
                val color = if (day == null) {
                    EMPTY
                } else {
                    colorFor(day.done, day.total, palette.accent)
                }
                views.setInt(
                    CELL_IDS[i],
                    "setBackgroundColor",
                    if (stale) NowPillWidgetProvider.dim(color) else color
                )
                if (day != null) {
                    views.setCharSequence(
                        CELL_IDS[i],
                        "setContentDescription",
                        "${day.date}: ${day.done}/${day.total}"
                    )
                }
            }
            views.setOnClickPendingIntent(
                R.id.widget_root, NowPillWidgetProvider.openAppPendingIntent(context)
            )
            NowPillWidgetProvider.applyStaleState(views, context, s, intArrayOf())
            return views
        }
    }
}
