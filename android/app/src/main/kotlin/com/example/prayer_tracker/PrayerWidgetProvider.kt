package com.example.prayer_tracker

import android.app.AlarmManager
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider

class PrayerWidgetProvider : HomeWidgetProvider() {

    private val tapIds = intArrayOf(R.id.tap0, R.id.tap1, R.id.tap2, R.id.tap3, R.id.tap4)

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        // Wake the widget up at every prayer time so it redraws itself
        scheduleRefreshAlarms(context, widgetData.getString("refresh_times", "") ?: "")

        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.prayer_widget).apply {
                // The day the widget is currently showing
                val day = widgetData.getString("widget_day", "") ?: ""

                // Tapping the label area opens the app on that day
                setOnClickPendingIntent(
                    R.id.widget_root,
                    HomeWidgetLaunchIntent.getActivity(
                        context,
                        MainActivity::class.java,
                        Uri.parse("prayerwidget://open?d=$day")
                    )
                )

                showPicture(context, widgetData, appWidgetManager.getAppWidgetOptions(widgetId))

                // Each circle ticks that prayer for the day the picture shows
                for (i in 0..4) {
                    val uri = Uri.parse("prayerwidget://tick?d=$day&i=$i")
                    setOnClickPendingIntent(
                        tapIds[i],
                        HomeWidgetBackgroundIntent.getBroadcast(context, uri)
                    )
                }
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    // You resized the widget: draw it again in its new size
    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        onUpdate(
            context,
            appWidgetManager,
            intArrayOf(appWidgetId),
            HomeWidgetPlugin.getData(context)
        )
    }

    private fun RemoteViews.showPicture(
        context: Context,
        data: SharedPreferences,
        options: Bundle
    ) {
        val light: Bitmap
        val dark: Bitmap
        val card = PrayerWidgetCard.from(data)
        if (card != null) {
            val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
            val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
            light = card.draw(context, width, height, WidgetColors.light)
            dark = card.draw(context, width, height, WidgetColors.dark)
        } else {
            // Just updated from version 1.0: keep its picture until the app is opened
            val old = data.getString("prayer_widget_image", null)
                ?.let { BitmapFactory.decodeFile(it) } ?: return
            light = old
            dark = old
        }

        if (Build.VERSION.SDK_INT >= 31) {
            // Android switches the picture itself with light/dark mode
            setIcon(
                R.id.widget_image,
                "setImageIcon",
                Icon.createWithBitmap(light),
                Icon.createWithBitmap(dark)
            )
        } else {
            val mode = context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
            setImageViewBitmap(
                R.id.widget_image,
                if (mode == Configuration.UI_MODE_NIGHT_YES) dark else light
            )
        }
    }

    private fun scheduleRefreshAlarms(context: Context, csv: String) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val now = System.currentTimeMillis()
        csv.split(",")
            .mapNotNull { it.trim().toLongOrNull() }
            .filter { it > now }
            .forEach { time ->
                val pending = HomeWidgetBackgroundIntent.getBroadcast(
                    context,
                    Uri.parse("prayerwidget://refresh?t=$time")
                )
                try {
                    alarmManager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time, pending)
                } catch (e: SecurityException) {
                    alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time, pending)
                }
            }
    }
}
