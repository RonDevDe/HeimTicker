package de.tvlight.tvlight

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.os.Bundle
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject

/**
 * Startbildschirm-Widget. Zeichnet nur, was die App als Schnappschuss abgelegt hat
 * (home_widget speichert ihn in den SharedPreferences "HomeWidgetPreferences").
 * Jede Widget-Instanz merkt sich die gewählte Kachel unter "tile_<widgetId>".
 */
class TvlWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) update(context, manager, id)
    }

    /** ab 0.8.0: Größe im Launcher geändert → Inhalt an den echten Platz anpassen. */
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, newOptions: Bundle) {
        update(context, manager, id)
    }

    override fun onDeleted(context: Context, ids: IntArray) {
        val e = prefs(context).edit()
        for (id in ids) e.remove("tile_$id")
        e.apply()
    }

    companion object {
        private const val SNAPSHOT_KEY = "tvlight_snapshot"

        fun prefs(ctx: Context): SharedPreferences =
            ctx.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)

        fun snapshot(ctx: Context): JSONObject? = try {
            prefs(ctx).getString(SNAPSHOT_KEY, null)?.let { JSONObject(it) }
        } catch (e: Exception) {
            null
        }

        private val typeLabels = mapOf(
            "PORTFOLIO" to "Portfolio-Kennzahlen",
            "PORTFOLIO_CHART" to "Portfolio-Chart",
            "POSITIONEN" to "Positionen G/V",
            "EINZELWERT" to "Einzelwert",
            "KURSCHART" to "Kurschart",
            "FAVORITEN" to "Favoriten",
            "NACHRICHTEN" to "Nachrichten",
            "ANALYSE" to "Analyse",
            "VERGLEICH" to "Vergleich",
            "LISTE" to "Liste",
            "PORTFOLIO_BENCH" to "Portfolio gegen Benchmark",
            "KURS_BENCH" to "Wert gegen Benchmark",
            "AMPEL" to "Indikator-Ampel",
            "FUNDAMENTAL" to "Fundamentaldaten",
            "ONLINE" to "Online-Abfrage",
            "EDELMETALL" to "Edelmetall",
            "BERICHTE" to "Berichte",
            "WISSEN" to "Wissen"
        )

        /** Aufgelöster Stil einer Kachel (ab 0.5.1, Feld "style" im Schnappschuss). */
        class Style(
            val bg: Int, val alpha: Float, val text: Int, val sec: Int, val accent: Int,
            val up: Int, val down: Int, val layout: String, val showChart: Boolean
        )

        fun styleOf(tile: JSONObject?): Style {
            val s = tile?.optJSONObject("style")
            return Style(
                parseColor(s?.optString("bg"), Color.WHITE),
                (s?.optDouble("alpha", 0.95) ?: 0.95).toFloat(),
                parseColor(s?.optString("text"), Color.rgb(17, 17, 17)),
                parseColor(s?.optString("sec"), Color.rgb(102, 102, 102)),
                parseColor(s?.optString("accent"), Color.rgb(46, 109, 180)),
                parseColor(s?.optString("up"), Color.rgb(46, 125, 50)),
                parseColor(s?.optString("down"), Color.rgb(198, 40, 40)),
                s?.optString("layout", "STANDARD") ?: "STANDARD",
                s?.optBoolean("showChart", true) ?: true
            )
        }

        /** Abgerundete Fläche in Farbe und Deckkraft des Stils. */
        private fun bgBitmap(st: Style): Bitmap {
            val w = 400
            val h = 400
            val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val p = Paint(Paint.ANTI_ALIAS_FLAG)
            p.color = st.bg
            p.alpha = (st.alpha.coerceIn(0f, 1f) * 255).toInt()
            Canvas(bmp).drawRoundRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), 36f, 36f, p)
            return bmp
        }

        // Bestehende Dashboard-IDs bleiben gültig; Android-Konfigurationen haben einen eigenen Namensraum.
        private const val ANDROID_PREFIX = "android:"

        fun tiles(ctx: Context): List<Pair<String, String>> {
            val snap = snapshot(ctx) ?: return emptyList()
            val out = ArrayList<Pair<String, String>>()
            fun addTiles(arr: JSONArray?, prefix: String, source: String) {
                if (arr == null) return
                for (i in 0 until arr.length()) {
                    val t = arr.optJSONObject(i) ?: continue
                    val type = typeLabels[t.optString("type")] ?: t.optString("type")
                    val period = t.optString("rangeLabel")
                    val label = listOf(source, t.optString("title"), type, period)
                        .filter { it.isNotBlank() }.distinct().joinToString(" · ")
                    out.add(Pair(prefix + t.optString("id"), label))
                }
            }
            addTiles(snap.optJSONArray("androidTiles"), ANDROID_PREFIX, "Android")
            addTiles(snap.optJSONArray("tiles"), "", "App-Kachel")
            return out
        }

        fun update(ctx: Context, manager: AppWidgetManager, widgetId: Int) {
            val views = RemoteViews(ctx.packageName, R.layout.tvl_widget)
            val snap = snapshot(ctx)
            val wanted = prefs(ctx).getString("tile_$widgetId", "") ?: ""
            val tile = when {
                wanted.isEmpty() -> snap?.optJSONArray("tiles")?.optJSONObject(0)
                    ?: snap?.optJSONArray("androidTiles")?.optJSONObject(0)
                wanted.startsWith(ANDROID_PREFIX) ->
                    findTile(snap?.optJSONArray("androidTiles"), wanted.removePrefix(ANDROID_PREFIX))
                else -> findTile(snap?.optJSONArray("tiles"), wanted)
            }
            if (tile == null) {
                views.setTextViewText(R.id.tvl_title, "HeimTicker")
                views.setTextViewText(R.id.tvl_headline, "–")
                views.setTextViewText(R.id.tvl_sub, if (snap == null || wanted.isEmpty())
                    "In der App ein Widget anlegen" else "Widget neu konfigurieren")
                views.setViewVisibility(R.id.tvl_title, View.VISIBLE)
                views.setViewVisibility(R.id.tvl_chart, View.GONE)
                views.setViewVisibility(R.id.tvl_chart_top, View.GONE)
                views.setViewVisibility(R.id.tvl_spark, View.GONE)
                views.setTextViewText(R.id.tvl_rows, "")
            } else {
                val st = styleOf(tile)
                // ab 0.8.0: Titel ein/aus, Titel- und Schriftgröße aus dem Widget-Stil; echte Höhe aus dem Launcher
                val sj = tile.optJSONObject("style")
                val showTitle = sj?.optBoolean("showTitle", true) ?: true
                val ff = (sj?.optDouble("fontFactor", 1.0) ?: 1.0).toFloat()
                val tf = (sj?.optDouble("titleFactor", 1.0) ?: 1.0).toFloat()
                val hDp = manager.getAppWidgetOptions(widgetId)?.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0) ?: 0
                views.setViewVisibility(R.id.tvl_title, if (showTitle) View.VISIBLE else View.GONE)
                views.setTextViewTextSize(R.id.tvl_title, TypedValue.COMPLEX_UNIT_SP, 13f * ff * tf)
                views.setTextViewTextSize(R.id.tvl_headline, TypedValue.COMPLEX_UNIT_SP, 22f * ff)
                views.setTextViewTextSize(R.id.tvl_sub, TypedValue.COMPLEX_UNIT_SP, 12f * ff)
                views.setTextViewTextSize(R.id.tvl_rows, TypedValue.COMPLEX_UNIT_SP, 11f * ff)
                views.setImageViewBitmap(R.id.tvl_bg, bgBitmap(st))
                views.setTextColor(R.id.tvl_title, st.sec)
                views.setTextColor(R.id.tvl_headline, st.text)
                views.setTextColor(R.id.tvl_rows, st.text)
                views.setTextColor(R.id.tvl_stamp, st.sec)
                views.setTextViewText(R.id.tvl_title, tile.optString("title"))
                views.setTextViewText(R.id.tvl_headline, tile.optString("headline", "–"))
                views.setTextViewText(R.id.tvl_sub, tile.optString("sub"))
                val color = colorFor(tile.opt("up"), st)
                views.setTextColor(R.id.tvl_sub, color)
                val spark = tile.optJSONArray("spark")
                val chart = tile.optJSONObject("chart")
                // Unter 100 dp Höhe nur Kennzahl; Chart erst ab 150 dp (0 = Launcher meldet keine Größe)
                val small = tile.optString("size") == "S" || hDp in 1..99
                val noVisual = !st.showChart || st.layout == "ZEILEN" || st.layout == "RASTER"
                val showChart = chart != null && !small && !noVisual && (hDp == 0 || hDp >= 150)
                val chartTop = showChart && st.layout == "CHARTOBEN"
                views.setViewVisibility(R.id.tvl_chart, if (showChart && !chartTop) View.VISIBLE else View.GONE)
                views.setViewVisibility(R.id.tvl_chart_top, if (chartTop) View.VISIBLE else View.GONE)
                if (showChart) {
                    views.setImageViewBitmap(if (chartTop) R.id.tvl_chart_top else R.id.tvl_chart, chartBitmap(chart!!, st))
                }
                val showSpark = !showChart && !noVisual && !small && spark != null && spark.length() >= 2 && (hDp == 0 || hDp >= 120)
                views.setViewVisibility(R.id.tvl_spark, if (showSpark) View.VISIBLE else View.GONE)
                if (showSpark) views.setImageViewBitmap(R.id.tvl_spark, sparkBitmap(spark!!, color))
                val headDp = (if (showTitle) 18f * ff * tf else 0f) + 30f * ff + 16f * ff + 14f
                val rowDp = 11f * ff * 1.45f
                val maxRows = when {
                    small -> 0
                    showChart -> if (hDp == 0 || hDp >= 230) 3 else 1
                    hDp > 0 -> maxOf(1, ((hDp - 24f - headDp - (if (showSpark) 48f else 0f)) / rowDp).toInt())
                    else -> 12
                }
                views.setTextViewText(
                    R.id.tvl_rows,
                    if (st.layout == "RASTER") gridText(tile.optJSONArray("rows"), st) else rowsText(tile.optJSONArray("rows"), maxRows, st)
                )
            }
            val stamp = snap?.optString("updatedLabel") ?: ""
            val period = tile?.optString("rangeLabel").orEmpty()
            views.setTextViewText(R.id.tvl_stamp, if (period.isEmpty()) stamp else "$period · $stamp")
            val launch = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)
            if (launch != null) {
                val pi = PendingIntent.getActivity(
                    ctx, widgetId, launch,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setOnClickPendingIntent(R.id.tvl_root, pi)
            }
            manager.updateAppWidget(widgetId, views)
        }

        private fun findTile(arr: JSONArray?, id: String): JSONObject? {
            if (arr == null || arr.length() == 0) return null
            for (i in 0 until arr.length()) {
                val t = arr.optJSONObject(i) ?: continue
                if (t.optString("id") == id) return t
            }
            return null // Gelöschte Auswahl nie durch eine fremde Kachel ersetzen.
        }

        private fun colorFor(up: Any?, st: Style): Int = when (up) {
            true -> st.up
            false -> st.down
            else -> st.sec
        }

        /** Zeilen mit farbiger Veränderung (Plus/Minus in den Stilfarben). */
        private fun rowsText(rows: JSONArray?, max: Int, st: Style): CharSequence {
            if (rows == null || max <= 0) return ""
            val sb = SpannableStringBuilder()
            for (i in 0 until minOf(rows.length(), max)) {
                val r = rows.optJSONObject(i) ?: continue
                if (sb.isNotEmpty()) sb.append('\n')
                val label = r.optString("label").let { if (it.length > 16) it.substring(0, 15) + "…" else it }
                sb.append(label.padEnd(17))
                sb.append(r.optString("value").padStart(14))
                val ch = r.optString("change")
                if (ch.isNotEmpty()) {
                    sb.append(" ")
                    val start = sb.length
                    sb.append(ch.padStart(9))
                    sb.setSpan(ForegroundColorSpan(colorFor(r.opt("up"), st)), start, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                }
            }
            return sb
        }

        /** Raster: zwei Werte je Zeile, nur Name und Veränderung. */
        private fun gridText(rows: JSONArray?, st: Style): CharSequence {
            if (rows == null) return ""
            val sb = SpannableStringBuilder()
            for (i in 0 until minOf(rows.length(), 12)) {
                val r = rows.optJSONObject(i) ?: continue
                if (i % 2 == 0 && i > 0) sb.append('\n') else if (i % 2 == 1) sb.append("  ")
                val label = r.optString("label").let { if (it.length > 10) it.substring(0, 9) + "…" else it }
                sb.append(label.padEnd(10))
                val start = sb.length
                sb.append(r.optString("change").padStart(8))
                sb.setSpan(ForegroundColorSpan(colorFor(r.opt("up"), st)), start, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
            return sb
        }

        private fun parseColor(hex: String?, fallback: Int): Int = try {
            if (hex.isNullOrEmpty()) fallback else Color.parseColor(hex)
        } catch (e: IllegalArgumentException) {
            fallback
        }

        /** Linien (Wert, Invest, Verkäufe bzw. Kurs) oben, Gewinn/Verlust-Balken darunter. */
        private fun chartBitmap(chart: JSONObject, st: Style): Bitmap {
            val w = 600
            val h = 260
            val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val c = Canvas(bmp)
            val lines = chart.optJSONArray("lines") ?: JSONArray()
            val colors = chart.optJSONArray("colors") ?: JSONArray()
            val bars = chart.optJSONArray("bars")
            val hasBars = bars != null && bars.length() > 0
            val lineH = if (hasBars) (h * 0.65f) else h.toFloat()
            var lo = Double.MAX_VALUE
            var hi = -Double.MAX_VALUE
            var n = 0
            for (k in 0 until lines.length()) {
                val l = lines.optJSONArray(k) ?: continue
                n = maxOf(n, l.length())
                for (i in 0 until l.length()) {
                    if (l.isNull(i)) continue
                    val v = l.optDouble(i)
                    if (v.isNaN()) continue
                    if (v < lo) lo = v
                    if (v > hi) hi = v
                }
            }
            if (n < 2) return bmp
            if (hi == lo) {
                hi += 1.0
                lo -= 1.0
            }
            val grid = Paint(Paint.ANTI_ALIAS_FLAG)
            grid.color = st.sec
            grid.alpha = 60
            grid.strokeWidth = 1f
            for (g in 0..3) {
                val y = 2 + (lineH - 4) * g / 3f
                c.drawLine(0f, y, w.toFloat(), y, grid)
            }
            for (k in lines.length() - 1 downTo 0) {
                val l = lines.optJSONArray(k) ?: continue
                val p = Paint(Paint.ANTI_ALIAS_FLAG)
                p.color = if (lines.length() == 1) st.accent else parseColor(colors.optString(k, null), st.accent)
                p.strokeWidth = if (k == 0) 4f else 3f
                p.style = Paint.Style.STROKE
                val path = Path()
                var started = false
                for (i in 0 until l.length()) {
                    if (l.isNull(i) || l.optDouble(i).isNaN()) { started = false; continue }
                    val x = (w - 4) * i.toFloat() / (n - 1) + 2
                    val y = (lineH - 4) - ((l.optDouble(i) - lo) / (hi - lo) * (lineH - 8)).toFloat()
                    if (!started) path.moveTo(x, y) else path.lineTo(x, y)
                    started = true
                }
                c.drawPath(path, p)
            }
            if (hasBars) {
                val top = lineH + 6
                val bh = h - top - 2
                var bLo = 0.0
                var bHi = 0.0
                for (i in 0 until bars!!.length()) {
                    val v = bars.optDouble(i)
                    if (v < bLo) bLo = v
                    if (v > bHi) bHi = v
                }
                if (bHi == bLo) bHi = bLo + 1.0
                val zeroY = top + (bHi / (bHi - bLo) * bh).toFloat()
                c.drawLine(0f, zeroY, w.toFloat(), zeroY, grid)
                val bw = maxOf(2f, (w.toFloat() / bars.length()) * 0.7f)
                val pos = Paint()
                pos.color = st.up
                val neg = Paint()
                neg.color = st.down
                for (i in 0 until bars.length()) {
                    val v = bars.optDouble(i)
                    val x = (w - bw) * i.toFloat() / maxOf(1, bars.length() - 1)
                    val y = top + ((bHi - v) / (bHi - bLo) * bh).toFloat()
                    if (v >= 0) c.drawRect(x, y, x + bw, zeroY, pos) else c.drawRect(x, zeroY, x + bw, y, neg)
                }
            }
            return bmp
        }

        private fun sparkBitmap(values: JSONArray, color: Int): Bitmap {
            val w = 400
            val h = 80
            val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val c = Canvas(bmp)
            var lo = Double.MAX_VALUE
            var hi = -Double.MAX_VALUE
            for (i in 0 until values.length()) {
                val v = values.optDouble(i)
                if (v < lo) lo = v
                if (v > hi) hi = v
            }
            if (hi == lo) {
                hi += 1.0
                lo -= 1.0
            }
            val path = Path()
            val n = values.length()
            for (i in 0 until n) {
                val x = (w - 4) * i.toFloat() / (n - 1) + 2
                val y = (h - 4) - ((values.optDouble(i) - lo) / (hi - lo) * (h - 8)).toFloat()
                if (i == 0) path.moveTo(x, y) else path.lineTo(x, y)
            }
            val p = Paint(Paint.ANTI_ALIAS_FLAG)
            p.color = color
            p.strokeWidth = 4f
            p.style = Paint.Style.STROKE
            c.drawPath(path, p)
            return bmp
        }
    }
}
