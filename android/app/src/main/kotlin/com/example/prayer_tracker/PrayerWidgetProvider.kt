package com.example.prayer_tracker

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Build
import android.widget.RemoteViews
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import java.util.concurrent.TimeUnit

private val tapIds = intArrayOf(R.id.tap0, R.id.tap1, R.id.tap2, R.id.tap3, R.id.tap4)
private val circleIds =
    intArrayOf(R.id.circle0, R.id.circle1, R.id.circle2, R.id.circle3, R.id.circle4)
private val nameIds = intArrayOf(R.id.name0, R.id.name1, R.id.name2, R.id.name3, R.id.name4)

class PrayerWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        keepWorkManagerQuiet(context)

        // Wake the widget up at every prayer time so it redraws itself
        scheduleRefreshAlarms(context, widgetData.getString("refresh_times", "") ?: "")

        val content = WidgetContent.from(context, widgetData)
        if (content == null) {
            // just installed or updated: ask Flutter for what to show
            refreshIn(context, 0, "new")
            return
        }
        appWidgetManager.updateAppWidget(appWidgetIds, content.fullViews(context))
    }
}

// Tapping a circle ticks the prayer, tapping it again unticks it. This only
// changes that one circle, so the rest of the widget stays still.
class PrayerTapReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val day = intent.data?.getQueryParameter("d") ?: return
        val i = intent.data?.getQueryParameter("i")?.toIntOrNull() ?: return
        val data = HomeWidgetPlugin.getData(context)
        val content = WidgetContent.from(context, data) ?: return
        if (i !in 0..4 || day != content.day) return
        if (!content.done[i] && content.open[i] == "locked") return

        content.done[i] = !content.done[i]
        saveTicks(context, day, content.done)

        val manager = AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(ComponentName(context, PrayerWidgetProvider::class.java))
        val views = RemoteViews(context.packageName, R.layout.prayer_widget)
        content.showPrayer(context, views, i)
        content.showDetail(views)
        manager.partiallyUpdateAppWidget(ids, views)

        // The widget may now have another day to show. Wait first, so there is
        // time to undo a wrong tap. Every new tap starts the wait again.
        refreshIn(context, 8_000, "tap")
    }
}

private class WidgetContent(
    val day: String,
    val label: String,
    val next: String,
    val names: List<String>,
    val open: List<String>, // how each prayer looks while it isn't ticked
    val done: BooleanArray
) {
    companion object {
        fun from(context: Context, data: SharedPreferences): WidgetContent? {
            val day = data.getString("widget_day", null) ?: return null
            val names = data.getString("widget_names", null)?.split(",") ?: return null
            val open = data.getString("widget_open_states", null)?.split(",") ?: return null
            if (names.size != 5 || open.size != 5) return null
            return WidgetContent(
                day,
                data.getString("widget_label", "") ?: "",
                data.getString("widget_next", "") ?: "",
                names,
                open,
                readTicks(context, day)
            )
        }
    }

    fun fullViews(context: Context): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.prayer_widget)
        views.setTextViewText(R.id.widget_label, label)
        showDetail(views)
        // Tapping next to the circles opens the app on that day
        views.setOnClickPendingIntent(
            R.id.widget_root,
            HomeWidgetLaunchIntent.getActivity(
                context,
                MainActivity::class.java,
                Uri.parse("prayerwidget://open?d=$day")
            )
        )
        for (i in 0..4) {
            showPrayer(context, views, i)
            views.setTextViewText(nameIds[i], names[i])
            val tap = Intent(context, PrayerTapReceiver::class.java)
                .setData(Uri.parse("prayerwidget://tap?d=$day&i=$i"))
                .addFlags(Intent.FLAG_RECEIVER_FOREGROUND)
            views.setOnClickPendingIntent(
                tapIds[i],
                PendingIntent.getBroadcast(
                    context, 0, tap,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
            )
        }
        return views
    }

    fun showDetail(views: RemoteViews) {
        views.setTextViewText(
            R.id.widget_detail,
            next.ifEmpty { "${done.count { it }} of 5" }
        )
    }

    fun showPrayer(context: Context, views: RemoteViews, i: Int) {
        val state = if (done[i]) "done" else open[i]
        views.setImageViewResource(
            circleIds[i],
            when (state) {
                "done" -> R.drawable.widget_done
                "current" -> R.drawable.widget_current
                "missed" -> R.drawable.widget_missed
                else -> R.drawable.widget_locked
            }
        )
        val color = if (state == "locked") R.color.widget_subtle else R.color.widget_text
        if (Build.VERSION.SDK_INT >= 31) {
            views.setColor(nameIds[i], "setTextColor", color) // follows light/dark mode
        } else {
            views.setTextColor(nameIds[i], context.getColor(color))
        }
        val spoken = when (state) {
            "done" -> "prayed"
            "current" -> "not prayed yet"
            "missed" -> "missed"
            else -> "not yet time"
        }
        views.setContentDescription(tapIds[i], "${names[i]}, $spoken")
    }
}

// The ticks live where Flutter's shared_preferences keeps them
private fun ticks(context: Context) =
    context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)

private fun readTicks(context: Context, day: String): BooleanArray {
    val saved = ticks(context).getString("flutter.$day", null)
    return BooleanArray(5) { saved?.length == 5 && saved[it] == '1' }
}

private fun saveTicks(context: Context, day: String, done: BooleanArray) {
    ticks(context).edit()
        .putString("flutter.$day", done.joinToString("") { if (it) "1" else "0" })
        .commit()
}

// Asks Flutter to work out again what the widget shows
private fun refreshIn(context: Context, delay: Long, reason: String) {
    setAlarm(context, System.currentTimeMillis() + delay, "prayerwidget://refresh?t=$reason")
}

private fun scheduleRefreshAlarms(context: Context, csv: String) {
    val now = System.currentTimeMillis()
    csv.split(",")
        .mapNotNull { it.trim().toLongOrNull() }
        .filter { it > now }
        .forEach { setAlarm(context, it, "prayerwidget://refresh?t=$it") }
}

private fun setAlarm(context: Context, time: Long, uri: String) {
    val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
    val pending = HomeWidgetBackgroundIntent.getBroadcast(context, Uri.parse(uri))
    try {
        alarmManager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time, pending)
    } catch (e: SecurityException) {
        alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time, pending)
    }
}

// The widget plugin runs its background jobs with WorkManager, which switches a
// part of the app on before the first job and off after the last one. Android
// then rebuilds the widget each time, and it blinks. One job that is always
// waiting keeps that part switched on, so nothing changes.
private fun keepWorkManagerQuiet(context: Context) {
    WorkManager.getInstance(context).enqueueUniqueWork(
        "keep_widget_still",
        ExistingWorkPolicy.KEEP,
        OneTimeWorkRequestBuilder<NothingWorker>()
            .setInitialDelay(3650, TimeUnit.DAYS)
            .build()
    )
}

class NothingWorker(context: Context, params: WorkerParameters) : Worker(context, params) {
    override fun doWork(): Result = Result.success()
}
