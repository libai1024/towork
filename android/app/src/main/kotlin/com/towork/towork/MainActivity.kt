package com.towork.towork

import android.graphics.Color
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var reusingEngine = false
    override fun provideFlutterEngine(context: Context): FlutterEngine =
        MainFlutterEngine.get(context).also { reusingEngine = it.dartExecutor.isExecutingDart }
    override fun shouldDestroyEngineWithHost(): Boolean = false
    private var speech: SpeechBridge? = null
    private var documentExport: DocumentExportBridge? = null
    private var assetBridge: AssetBridge? = null
    private var assist: AssistBridge? = null
    private var updates: UpdateBridge? = null
    private var codeUpdates: CodeUpdateBridge? = null
    private var todayWidgetEntry: TodayWidgetEntryBridge? = null
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        speech = SpeechBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        documentExport = DocumentExportBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        assetBridge = AssetBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        assist = AssistBridge(this, flutterEngine.dartExecutor.binaryMessenger, ownsEngine = false)
        updates = UpdateBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        codeUpdates = CodeUpdateBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        todayWidgetEntry = TodayWidgetEntryBridge(flutterEngine.dartExecutor.binaryMessenger)
        todayWidgetEntry?.signalPending()
    }
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        todayWidgetEntry?.offer(intent)
    }
    @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (documentExport?.onResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (speech?.permissionResult(requestCode) == true) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }
    override fun onPause() { speech?.interrupt(); super.onPause() }
    override fun onResume() {
        super.onResume()
        UpdateRestart.dismissNotification(this)
    }
    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        // Eviction detaches the old host before the replacement binds channels.
        // Its later onDestroy must not clear the replacement's handlers.
        speech?.dispose()
        speech = null
        documentExport?.dispose()
        documentExport = null
        assetBridge?.dispose()
        assetBridge = null
        assist?.dispose()
        assist = null
        updates?.dispose()
        updates = null
        codeUpdates?.dispose()
        codeUpdates = null
        todayWidgetEntry?.dispose()
        todayWidgetEntry = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) {
            todayWidgetEntry?.offer(intent)
            // A retained engine already consumed its cold-start launch details.
            // A new Activity receives this tap in onCreate, not onNewIntent.
            if (reusingEngine && intent.action == "SELECT_NOTIFICATION" &&
                intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0
            ) {
                flutterEngine?.activityControlSurface?.onNewIntent(intent)
            }
        }
        QuickAskShortcuts.refreshPinned(this)
        // Flutter lays out controls with safe insets; the window background must
        // still extend behind punch holes on Android versions before API 35.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                } else {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                }
            }
        }
        // Keep the native startup frame consistent until Flutter applies its
        // shared system-bar style (also used after theme and route changes).
        @Suppress("DEPRECATION")
        window.statusBarColor = Color.TRANSPARENT
        @Suppress("DEPRECATION")
        window.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            @Suppress("DEPRECATION")
            window.navigationBarDividerColor = Color.TRANSPARENT
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            @Suppress("DEPRECATION")
            window.isStatusBarContrastEnforced = false
            window.isNavigationBarContrastEnforced = false
        }
    }
}
