package de.tvlight.tvlight

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Bundle
import android.widget.ArrayAdapter
import android.widget.ListView

/**
 * Wird beim Platzieren (und über "Widget neu konfigurieren") gestartet.
 * Eigene Android-Konfiguration oder vorhandene App-Kachel wählen.
 */
class TvlWidgetConfigActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setResult(RESULT_CANCELED)
        val widgetId = intent?.extras?.getInt(
            AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        if (widgetId == AppWidgetManager.INVALID_APPWIDGET_ID) {
            finish()
            return
        }
        title = "HeimTicker-Widget wählen"
        val tiles = TvlWidgetProvider.tiles(this)
        val labels = ArrayList<String>()
        labels.add("Erste App-Kachel (automatisch)")
        for (t in tiles) labels.add(t.second)

        val list = ListView(this)
        list.adapter = ArrayAdapter(this, android.R.layout.simple_list_item_1, labels)
        list.setOnItemClickListener { _, _, position, _ ->
            val tileId = if (position == 0) "" else tiles[position - 1].first
            TvlWidgetProvider.prefs(this).edit().putString("tile_$widgetId", tileId).apply()
            TvlWidgetProvider.update(this, AppWidgetManager.getInstance(this), widgetId)
            setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId))
            finish()
        }
        setContentView(list)
    }
}
