package app.nowpill

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import androidx.core.content.ContextCompat

/**
 * NowPill routine launcher widget (v0.60): one row per routine with its
 * remaining/total for today. Tapping a row starts that routine's runner when
 * two or more habits are left, otherwise opens that routine's habit list.
 *
 * Rows come from the persisted snapshot through a [RemoteViewsService]. The
 * decision between runner and list is made in [WidgetActionReceiver] from the
 * same snapshot the row was rendered from, so a tap never runs a routine the
 * user did not see.
 */
class NowPillRoutineWidgetProvider : NowPillWidgetProviderBase() {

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
            val views = RemoteViews(context.packageName, R.layout.nowpill_routine_widget)
            val config = WidgetConfigStore.get(context, appWidgetId)
            val palette = WidgetConfigStore.palette(context, config)
            views.setInt(
                R.id.routine_root,
                "setBackgroundResource",
                WidgetConfigStore.backgroundRes(config.opacity)
            )
            views.setTextColor(R.id.routine_title, palette.accent)

            val serviceIntent = Intent(context, NowPillRoutineWidgetService::class.java)
            serviceIntent.putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
            views.setRemoteAdapter(R.id.routine_list, serviceIntent)
            views.setEmptyView(R.id.routine_list, R.id.routine_empty)

            // One mutable broadcast template; each row fills in `routine:<id>`.
            val template = Intent(context, WidgetActionReceiver::class.java).apply {
                action = WidgetActionReceiver.ACTION_CHECK
            }
            val templatePending = PendingIntent.getBroadcast(
                context,
                4,
                template,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
            )
            views.setPendingIntentTemplate(R.id.routine_list, templatePending)
            views.setOnClickPendingIntent(
                R.id.routine_root,
                NowPillWidgetProvider.openAppPendingIntent(context)
            )
            NowPillWidgetProvider.applyStaleState(
                views, context, s,
                intArrayOf(R.id.routine_title)
            )
            return views
        }
    }
}

/** Supplies routine rows to the launcher widget from the persisted snapshot. */
class NowPillRoutineWidgetService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory =
        RoutineRemoteViewsFactory(
            applicationContext,
            intent.getIntExtra(
                AppWidgetManager.EXTRA_APPWIDGET_ID,
                AppWidgetManager.INVALID_APPWIDGET_ID
            )
        )
}

class RoutineRemoteViewsFactory(
    private val context: Context,
    private val appWidgetId: Int
) : RemoteViewsService.RemoteViewsFactory {

    private var rows: List<NowPillWidgetProvider.RoutineRow> = emptyList()
    private var stale = false
    private var palette = WidgetConfigStore.palette(
        context,
        WidgetConfigStore.get(context, appWidgetId)
    )

    override fun onCreate() {}

    override fun onDataSetChanged() {
        val snapshot = NowPillWidgetProvider.readSnapshot(context)
        palette = WidgetConfigStore.palette(
            context,
            WidgetConfigStore.get(context, appWidgetId)
        )
        rows = snapshot.routines
        stale = NowPillWidgetProvider.isStale(snapshot)
    }

    override fun onDestroy() {
        rows = emptyList()
    }

    override fun getCount(): Int = rows.size

    override fun getViewAt(position: Int): RemoteViews {
        val row = rows[position]
        val views = RemoteViews(context.packageName, R.layout.nowpill_routine_row)
        views.setTextViewText(R.id.routine_row_name, row.name)
        views.setTextViewText(
            R.id.routine_row_count,
            context.getString(R.string.widget_routine_left, row.remaining, row.total)
        )
        if (stale) {
            val staleColor = ContextCompat.getColor(context, R.color.widget_stale_text)
            views.setTextColor(R.id.routine_row_name, staleColor)
            views.setTextColor(R.id.routine_row_count, staleColor)
            views.setTextColor(R.id.routine_row_dot, NowPillWidgetProvider.dim(row.color))
        } else {
            views.setTextColor(R.id.routine_row_name, palette.text)
            views.setTextColor(R.id.routine_row_count, palette.subtext)
            views.setTextColor(R.id.routine_row_dot, row.color)
        }
        views.setOnClickFillInIntent(
            R.id.routine_row_root,
            Intent().putExtra(WidgetActionReceiver.EXTRA_PAYLOAD, "routine:${row.id}")
        )
        return views
    }

    override fun getLoadingView(): RemoteViews? = null

    override fun getViewTypeCount(): Int = 1

    override fun getItemId(position: Int): Long = rows[position].id.toLong()

    override fun hasStableIds(): Boolean = true
}
