package com.example.prayer_tracker

import android.content.Context
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Typeface

// The same colours as lib/theme.dart
class WidgetColors(
    card: String, text: String, subtle: String, accent: String,
    onAccent: String, missed: String, faint: String
) {
    val card = Color.parseColor(card)
    val text = Color.parseColor(text)
    val subtle = Color.parseColor(subtle)
    val accent = Color.parseColor(accent)
    val onAccent = Color.parseColor(onAccent)
    val missed = Color.parseColor(missed)
    val faint = Color.parseColor(faint)

    companion object {
        val light = WidgetColors(
            card = "#FFFFFF", text = "#22303D", subtle = "#566878", accent = "#456C8E",
            onAccent = "#FFFFFF", missed = "#AD6722", faint = "#BECAD5"
        )
        val dark = WidgetColors(
            card = "#202D39", text = "#EAF0F5", subtle = "#A9B8C6", accent = "#9CBEDB",
            onAccent = "#14222F", missed = "#E3AE74", faint = "#506272"
        )
    }
}

// Draws the widget. What it says comes from lib/prayer_logic.dart.
class PrayerWidgetCard(
    private val label: String,
    private val detail: String,
    private val names: List<String>,
    private val states: List<String>
) {
    companion object {
        fun from(data: SharedPreferences): PrayerWidgetCard? {
            val names = data.getString("widget_names", null)?.split(",") ?: return null
            val states = data.getString("widget_states", null)?.split(",") ?: return null
            if (names.size != 5 || states.size != 5) return null
            return PrayerWidgetCard(
                data.getString("widget_label", "") ?: "",
                data.getString("widget_detail", "") ?: "",
                names,
                states
            )
        }
    }

    // width and height in dp, as the home screen reports them (0 = unknown)
    fun draw(context: Context, width: Int, height: Int, c: WidgetColors): Bitmap {
        val w = (if (width > 0) width else 320).coerceIn(180, 600).toFloat()
        val h = (if (height > 0) height else 110).coerceIn(60, 400).toFloat()
        val density = context.resources.displayMetrics.density
        val bitmap = Bitmap.createBitmap(
            (w * density).toInt(), (h * density).toInt(), Bitmap.Config.ARGB_8888
        )
        val canvas = Canvas(bitmap)
        canvas.scale(density, density) // from here on, everything is in dp

        // everything grows or shrinks with the widget
        val k = minOf(w / 320f, h / 110f).coerceIn(0.6f, 1.5f)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG)
        val bold = Typeface.create("sans-serif-medium", Typeface.BOLD)
        val medium = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        val regular = Typeface.create("sans-serif", Typeface.NORMAL)

        paint.color = c.card
        canvas.drawRoundRect(0f, 0f, w, h, 24f, 24f, paint)

        // top line
        val top = 23f * k
        paint.textSize = 12.5f * k
        paint.letterSpacing = 0.02f
        paint.typeface = regular
        paint.color = c.subtle
        paint.textAlign = Paint.Align.RIGHT
        canvas.drawText(detail, w - 22f, top, paint)
        paint.typeface = bold
        paint.color = c.text
        paint.textAlign = Paint.Align.LEFT
        canvas.drawText(label, 22f, top, paint)

        // the five circles with their names, centred in the space below
        val radius = 15f * k
        val block = radius * 2 + 18f * k
        val centreY = (28f * k + h - 6f * k) / 2 - block / 2 + radius
        val cell = (w - 28f) / 5
        for (i in 0..4) {
            val x = 14f + cell * (i + 0.5f)
            val state = states[i]
            if (state == "done") {
                paint.color = c.accent
                canvas.drawCircle(x, centreY, radius, paint)
                drawTick(canvas, x, centreY, radius, c.onAccent)
            } else {
                paint.style = Paint.Style.STROKE
                paint.strokeWidth = 2f * k
                paint.color = when (state) {
                    "current" -> c.accent
                    "missed" -> c.missed
                    else -> c.faint
                }
                canvas.drawCircle(x, centreY, radius - k, paint)
                paint.style = Paint.Style.FILL
            }
            paint.typeface = medium
            paint.textSize = 12f * k
            paint.textAlign = Paint.Align.CENTER
            paint.color = if (state == "locked") c.subtle else c.text
            canvas.drawText(names[i], x, centreY + radius + 15.5f * k, paint)
        }
        return bitmap
    }

    private fun drawTick(canvas: Canvas, x: Float, y: Float, r: Float, color: Int) {
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            style = Paint.Style.STROKE
            strokeWidth = r * 0.17f
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        val path = Path().apply {
            moveTo(x - r * 0.46f, y + r * 0.04f)
            lineTo(x - r * 0.12f, y + r * 0.38f)
            lineTo(x + r * 0.48f, y - r * 0.32f)
        }
        canvas.drawPath(path, paint)
    }
}
