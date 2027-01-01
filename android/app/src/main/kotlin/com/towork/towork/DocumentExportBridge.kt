package com.towork.towork

import android.app.Activity
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/** Let the user choose a destination. The only permissible source is a
 * completed file in the per-export cache folder owned by the current app. */
class DocumentExportBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "towork/document-export")
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private class Pending(val file: File, val reply: MethodChannel.Result)
    private var pending: Pending? = null

    init { channel.setMethodCallHandler(::handle) }

    @Suppress("DEPRECATION")
    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "save") return result.notImplemented()
        if (pending != null || activity.isFinishing || activity.isDestroyed) {
            return result.error("export_unavailable", null, null)
        }
        val args = call.arguments as? Map<*, *>
        val folder = args?.get("batch") as? String
        val name = args?.get("name") as? String
        if (folder == null || name == null || !batchPattern.matches(folder) ||
            name.startsWith(".") || name.any { it == '/' || it == '\\' || it.isISOControl() }
        ) return result.error("export_invalid", null, null)
        val mime = types[name.substringAfterLast('.', "")]
            ?: return result.error("export_invalid", null, null)
        try {
            // Android can expose app storage under either /data/data or a
            // per-user alias. Resolve only the trusted root before comparing.
            val base = File(activity.cacheDir.canonicalFile, "towork-exports")
            val source = File(File(base, folder), name)
            if (source.canonicalFile != source.absoluteFile) {
                return result.error("export_invalid", null, null)
            }
            if (!source.isFile) {
                return result.error("export_missing", null, null)
            }
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = mime
                putExtra(Intent.EXTRA_TITLE, name)
            }
            pending = Pending(source, result)
            activity.startActivityForResult(intent, requestCode)
        } catch (_: Exception) {
            pending = null
            result.error("export_unavailable", null, null)
        }
    }

    fun onResult(code: Int, resultCode: Int, data: Intent?): Boolean {
        if (code != requestCode) return false
        val job = pending ?: return true
        pending = null
        val target = data?.data
        if (resultCode == Activity.RESULT_CANCELED) {
            job.reply.success(false)
        } else if (resultCode != Activity.RESULT_OK || target?.scheme != "content") {
            job.reply.error("export_destination", null, null)
        } else {
            val resolver = activity.applicationContext.contentResolver
            // A document provider may stream to a remote drive. Finish the
            // Flutter request only after the destination stream has closed.
            io.execute {
                try {
                    job.file.inputStream().buffered().use { input ->
                        val output = checkNotNull(resolver.openOutputStream(target, "w"))
                        output.use { input.copyTo(it, 64 * 1024) }
                    }
                    main.post { job.reply.success(true) }
                } catch (_: Exception) {
                    main.post { job.reply.error("export_write_failed", null, null) }
                }
            }
        }
        return true
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        pending?.reply?.success(false)
        pending = null
        io.shutdown()
    }

    private companion object {
        const val requestCode = 0x5477
        val batchPattern = Regex("item_[a-zA-Z0-9_-]{1,64}")
        val types = mapOf(
            "csv" to "text/csv",
            "json" to "application/json",
            "md" to "text/markdown",
            "png" to "image/png",
            "pdf" to "application/pdf",
            "zip" to "application/zip",
        )
    }
}
