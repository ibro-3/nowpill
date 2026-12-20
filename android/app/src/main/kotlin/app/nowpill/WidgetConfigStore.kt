package app.nowpill

import android.content.Context
import android.os.Build
import androidx.core.content.ContextCompat

/** Widget theme: NowPill's brand palette or the system (Material You) roles. */
enum class WidgetTheme { brand, dynamic }

/** Widget background treatment. */
enum class WidgetOpacity { solid, translucent, transparent }

/** Per-instance widget options, stored natively (the widget host owns ids). */
data class WidgetConfig(
    val theme: WidgetTheme = WidgetTheme.brand,
    val opacity: WidgetOpacity = WidgetOpacity.solid,
    /** Habits-list widget only; null = every habit. */
    val routineId: Int? = null
)

/**
 * The colors one widget instance renders with.
 *
 * The widget background is a fixed light surface, so the dynamic roles always
 * come from the light tonal palette even in night mode — dark-on-dark would be
 * unreadable there.
 */
data class WidgetPalette(
    val accent: Int,
    val text: Int,
    val subtext: Int,
    val streak: Int,
    val checkText: Int
)

/** Per-instance widget configuration persistence and palette resolution. */
object WidgetConfigStore {
    private const val PREFS = "nowpill_widget_config"
    private const val NO_ROUTINE = -1

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun get(context: Context, appWidgetId: Int): WidgetConfig {
        val p = prefs(context)
        return WidgetConfig(
            theme = WidgetTheme.values().getOrElse(
                p.getInt("theme_$appWidgetId", 0)
            ) { WidgetTheme.brand },
            opacity = WidgetOpacity.values().getOrElse(
                p.getInt("opacity_$appWidgetId", 0)
            ) { WidgetOpacity.solid },
            routineId = p.getInt("routine_$appWidgetId", NO_ROUTINE)
                .takeIf { it != NO_ROUTINE }
        )
    }

    fun save(context: Context, appWidgetId: Int, config: WidgetConfig) {
        prefs(context).edit()
            .putInt("theme_$appWidgetId", config.theme.ordinal)
            .putInt("opacity_$appWidgetId", config.opacity.ordinal)
            .putInt("routine_$appWidgetId", config.routineId ?: NO_ROUTINE)
            .apply()
    }

    fun delete(context: Context, appWidgetId: Int) {
        prefs(context).edit()
            .remove("theme_$appWidgetId")
            .remove("opacity_$appWidgetId")
            .remove("routine_$appWidgetId")
            .apply()
    }

    /** Launcher restore gives widgets new ids: carry their config over. */
    fun remap(context: Context, oldIds: IntArray, newIds: IntArray) {
        for (i in oldIds.indices) {
            if (i >= newIds.size) break
            save(context, newIds[i], get(context, oldIds[i]))
            delete(context, oldIds[i])
        }
    }

    fun backgroundRes(opacity: WidgetOpacity): Int = when (opacity) {
        WidgetOpacity.solid -> R.drawable.widget_background
        WidgetOpacity.translucent -> R.drawable.widget_background_translucent
        WidgetOpacity.transparent -> R.drawable.widget_background_transparent
    }

    fun palette(context: Context, config: WidgetConfig): WidgetPalette {
        if (config.theme == WidgetTheme.dynamic &&
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S
        ) {
            return WidgetPalette(
                accent = context.getColor(android.R.color.system_accent1_600),
                text = context.getColor(android.R.color.system_neutral1_900),
                subtext = context.getColor(android.R.color.system_neutral1_700),
                streak = context.getColor(android.R.color.system_accent2_600),
                checkText = context.getColor(android.R.color.system_accent1_700)
            )
        }
        return WidgetPalette(
            accent = 0xFF2DD4A8.toInt(),
            text = 0xFF1B1B1F.toInt(),
            subtext = 0xFF5F5F66.toInt(),
            streak = 0xFFFF6B5E.toInt(),
            checkText = ContextCompat.getColor(context, R.color.widget_check_text)
        )
    }
}
