package app.nowpill

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Bundle
import android.view.View
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.LinearLayout
import android.widget.RadioGroup
import android.widget.Spinner

/**
 * Per-instance widget configuration, launched by the widget host when a
 * widget is placed (`android:configure` in each provider info).
 *
 * Framework views only: the app UI is Flutter, but a widget configuration
 * activity is a native Android surface. Nothing here writes app data.
 *
 * Configure contract: OK returns RESULT_OK with the widget id; Cancel/back
 * returns RESULT_CANCELED and the host discards the instance. The app never
 * deletes the widget itself.
 */
class WidgetConfigActivity : Activity() {

    private var appWidgetId = AppWidgetManager.INVALID_APPWIDGET_ID
    private var routineIds: List<Int?> = listOf(null)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setResult(RESULT_CANCELED)
        appWidgetId = intent?.extras?.getInt(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        if (appWidgetId == AppWidgetManager.INVALID_APPWIDGET_ID) {
            finish()
            return
        }
        setContentView(R.layout.widget_config_activity)

        val themeGroup = findViewById<RadioGroup>(R.id.config_theme_group)
        val opacityGroup = findViewById<RadioGroup>(R.id.config_opacity_group)
        val routineRow = findViewById<LinearLayout>(R.id.config_routine_row)
        val routineSpinner = findViewById<Spinner>(R.id.config_routine_spinner)

        val existing = WidgetConfigStore.get(this, appWidgetId)
        when (existing.theme) {
            WidgetTheme.brand -> themeGroup.check(R.id.config_theme_brand)
            WidgetTheme.dynamic -> themeGroup.check(R.id.config_theme_dynamic)
        }
        when (existing.opacity) {
            WidgetOpacity.solid -> opacityGroup.check(R.id.config_opacity_solid)
            WidgetOpacity.translucent -> opacityGroup.check(R.id.config_opacity_translucent)
            WidgetOpacity.transparent -> opacityGroup.check(R.id.config_opacity_transparent)
        }

        // The habit source filter only means something for the habits list.
        val provider = AppWidgetManager.getInstance(this)
            .getAppWidgetInfo(appWidgetId)?.provider?.className
        val isHabitsWidget = provider == NowPillHabitsWidgetProvider::class.java.name
        routineRow.visibility = if (isHabitsWidget) View.VISIBLE else View.GONE
        if (isHabitsWidget) {
            val routines = NowPillWidgetProvider.readSnapshot(this).routines
            routineIds = listOf(null) + routines.map { it.id }
            val labels = listOf(getString(R.string.widget_config_all_habits)) +
                routines.map { it.name }
            routineSpinner.adapter = ArrayAdapter(
                this,
                android.R.layout.simple_spinner_dropdown_item,
                labels
            )
            routineSpinner.setSelection(
                routineIds.indexOf(existing.routineId).coerceAtLeast(0)
            )
        }

        findViewById<Button>(R.id.config_cancel).setOnClickListener { finish() }
        findViewById<Button>(R.id.config_ok).setOnClickListener {
            val config = WidgetConfig(
                theme = if (themeGroup.checkedRadioButtonId == R.id.config_theme_dynamic) {
                    WidgetTheme.dynamic
                } else WidgetTheme.brand,
                opacity = when (opacityGroup.checkedRadioButtonId) {
                    R.id.config_opacity_translucent -> WidgetOpacity.translucent
                    R.id.config_opacity_transparent -> WidgetOpacity.transparent
                    else -> WidgetOpacity.solid
                },
                routineId = if (isHabitsWidget) {
                    routineIds.getOrNull(routineSpinner.selectedItemPosition)
                } else null
            )
            WidgetConfigStore.save(this, appWidgetId, config)
            // Re-render every instance with its own config; the list widget
            // also needs its rows rebuilt.
            NowPillWidgetProvider.refreshAll(this)
            setResult(
                RESULT_OK,
                Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
            )
            finish()
        }
    }
}
