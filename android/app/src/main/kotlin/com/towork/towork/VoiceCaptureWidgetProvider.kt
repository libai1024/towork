package com.towork.towork

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.widget.RemoteViews

/**
 * Independent home-screen quick voice-capture widget.
 *
 * Launches the translucent quick-capture panel with one tap while leaving
 * [TodayWidgetProvider] exclusively bound to opening Today's task list.
 */
class VoiceCaptureWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) {
            val open = PendingIntent.getActivity(
                context,
                id,
                AssistActivity.voiceCaptureWidgetIntent(context, id),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            val views = RemoteViews(context.packageName, R.layout.voice_capture_widget).apply {
                setOnClickPendingIntent(android.R.id.background, open)
            }
            manager.updateAppWidget(id, views)
        }
    }
}
