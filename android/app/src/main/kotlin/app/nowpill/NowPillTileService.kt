package app.nowpill

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/**
 * Quick Settings tile: checks the next undone habit through the same
 * [WidgetActionReceiver] path as the home-screen widgets (the live engine when
 * the app is open, a headless engine otherwise). Opens the app when there is
 * nothing left to check.
 *
 * No database access happens here: the tile reads the snapshot the Flutter
 * side already persists for the widgets.
 */
class NowPillTileService : TileService() {

    override fun onStartListening() {
        super.onStartListening()
        updateTile()
    }

    private fun updateTile() {
        val tile = qsTile ?: return
        val next = nextHabit(applicationContext)
        tile.label = if (next != null) {
            getString(R.string.tile_check, next.name)
        } else {
            getString(R.string.tile_open)
        }
        tile.state = if (next != null) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.updateTile()
    }

    override fun onClick() {
        super.onClick()
        val context = applicationContext
        val next = nextHabit(context)
        if (next == null) {
            openApp(context)
            return
        }
        context.sendBroadcast(
            Intent(context, WidgetActionReceiver::class.java).apply {
                action = WidgetActionReceiver.ACTION_CHECK
                putExtra(WidgetActionReceiver.EXTRA_PAYLOAD, "check:${next.id}")
            }
        )
    }

    private fun nextHabit(context: Context): NowPillWidgetProvider.HabitRow? =
        NowPillWidgetProvider.readSnapshot(context).habits.firstOrNull { !it.done }

    private fun openApp(context: Context) {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            data = android.net.Uri.parse("nowpill://today")
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startActivityAndCollapse(
                PendingIntent.getActivity(
                    context,
                    0,
                    intent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
            )
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(intent)
        }
    }
}
