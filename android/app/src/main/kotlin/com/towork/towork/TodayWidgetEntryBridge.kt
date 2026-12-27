package com.towork.towork

import android.content.Intent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Only accepts a fixed, read-only destination. No caller-supplied routes or data. */
internal class TodayWidgetEntryBridge(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "towork/android-today-widget-entry")

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "takeOpenToday" -> {
                    val pending = openPending
                    openPending = false
                    result.success(pending)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun offer(intent: Intent?) {
        if (intent?.action != ACTION_OPEN_TODAY) return
        openPending = true
        signalPending()
    }

    fun signalPending() {
        if (openPending) channel.invokeMethod("openTodayAvailable", null)
    }

    fun dispose() = channel.setMethodCallHandler(null)

    companion object {
        const val ACTION_OPEN_TODAY = "com.towork.towork.action.OPEN_TODAY_WIDGET"

        // Accessed only on the Android main thread. A fixed navigation request is
        // idempotent; preserve it across Activity reattachment until Dart drains it.
        private var openPending = false
    }
}
