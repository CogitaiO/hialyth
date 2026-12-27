package com.cogitaio.hialyth

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

/**
 * Android side of the diagnostics report bridge.
 *
 * Reports are private cache files exposed read-only through a dedicated
 * FileProvider. Disk work runs off the UI thread and all errors are generic.
 */
class DiagnosticsShare(
    private val context: Context,
    private val activity: Activity,
) : MethodChannel.MethodCallHandler {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "hialyth-diagnostics").apply { isDaemon = true }
    }
    private val pendingResults = mutableSetOf<MethodChannel.Result>()

    @Volatile
    private var closed = false

    init {
        try {
            worker.execute { runCatching { cleanupOldReports(System.currentTimeMillis()) } }
        } catch (_: RejectedExecutionException) {
        }
    }

    fun close() {
        if (Looper.myLooper() != Looper.getMainLooper()) {
            mainHandler.post { close() }
            return
        }
        if (closed) return
        closed = true
        worker.shutdownNow()
        val waiting = pendingResults.toList()
        pendingResults.clear()
        for (result in waiting) {
            result.error("unavailable", "Diagnostics channel closed", null)
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (closed) {
            result.error("unavailable", "Diagnostics channel is unavailable", null)
            return
        }
        when (call.method) {
            "environment" -> result.success(environment())
            "share" -> share(call, result)
            else -> result.notImplemented()
        }
    }

    private fun environment(): Map<String, Any> {
        val info = runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageInfo(
                    context.packageName,
                    PackageManager.PackageInfoFlags.of(0),
                )
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.getPackageInfo(context.packageName, 0)
            }
        }.getOrNull()
        val version = info?.versionName ?: ""
        val build = info?.let {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                it.longVersionCode.toInt()
            } else {
                @Suppress("DEPRECATION")
                it.versionCode
            }
        } ?: 0
        return mapOf(
            "version" to version,
            "build" to build,
            "sdk" to Build.VERSION.SDK_INT,
            "model" to (Build.MODEL ?: ""),
            "abi" to (Build.SUPPORTED_ABIS?.firstOrNull() ?: ""),
        )
    }

    private fun share(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        val id = args?.get("id") as? String
        val bytes = args?.get("bytes") as? ByteArray
        if (id == null || !ID_PATTERN.matches(id) ||
            bytes == null || bytes.isEmpty() || bytes.size > MAX_REPORT_BYTES
        ) {
            result.error("invalid_arguments", "Invalid diagnostics report request", null)
            return
        }
        if (pendingResults.isNotEmpty()) {
            result.error("unavailable", "Report preparation already pending", null)
            return
        }
        pendingResults.add(result)
        // Expire before the Dart fallback. A late worker must never present
        // a chooser after the user has left the waiting state.
        mainHandler.postDelayed({
            complete(result, "timeout", "Report preparation timed out")
        }, 12_000L)
        try {
            worker.execute { prepareAndShare(id, bytes, result) }
        } catch (_: RejectedExecutionException) {
            pendingResults.remove(result)
            result.error("unavailable", "Diagnostics channel is unavailable", null)
        }
    }

    private fun prepareAndShare(id: String, bytes: ByteArray, result: MethodChannel.Result) {
        if (closed) {
            mainHandler.post { complete(result, "unavailable", "Diagnostics channel is unavailable") }
            return
        }
        runCatching { cleanupOldReports(System.currentTimeMillis()) }
        val file = try {
            saveReport(id, bytes)
        } catch (_: Exception) {
            mainHandler.post {
                complete(result, "storage_failed", "Unable to prepare diagnostics report")
            }
            return
        }
        if (closed) {
            runCatching { file.delete() }
            mainHandler.post { complete(result, "unavailable", "Diagnostics channel is unavailable") }
            return
        }
        mainHandler.post { presentChooser(file, result) }
    }

    private fun presentChooser(file: File, result: MethodChannel.Result) {
        if (closed || !pendingResults.contains(result)) {
            scheduleDelete(file)
            return
        }
        if (activity.isFinishing || activity.isDestroyed) {
            scheduleDelete(file)
            complete(result, "unavailable", "Activity is unavailable")
            return
        }
        try {
            val uri = FileProvider.getUriForFile(context, "${context.packageName}.diagnostics", file)
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "application/zip"
                putExtra(Intent.EXTRA_STREAM, uri)
                clipData = ClipData.newUri(context.contentResolver, "Hialyth diagnostics", uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(send, null).apply {
                clipData = send.clipData
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            activity.startActivity(chooser)
            complete(result, null, null)
        } catch (_: ActivityNotFoundException) {
            scheduleDelete(file)
            complete(result, "unavailable", "No app is available to share diagnostics")
        } catch (_: Exception) {
            scheduleDelete(file)
            complete(result, "share_failed", "Unable to share diagnostics report")
        }
    }

    private fun complete(result: MethodChannel.Result, errorCode: String?, message: String?) {
        if (!pendingResults.remove(result)) return
        if (errorCode == null) {
            result.success(null)
        } else {
            result.error(errorCode, message ?: "Diagnostics error", null)
        }
    }

    private fun saveReport(id: String, bytes: ByteArray): File {
        val directory = File(context.cacheDir, DIAGNOSTICS_DIR)
        if (!directory.exists() && !directory.mkdirs() && !directory.isDirectory) {
            throw IOException("Cannot create diagnostics directory")
        }
        if (!directory.isDirectory) throw IOException("Diagnostics path is not a directory")
        // A late cleanup from a timed-out attempt must not remove a retry.
        val target = File(directory, "hialyth-diagnostics-$id-${System.nanoTime()}.zip")
        val temp = File(directory, ".hialyth-diagnostics-$id-${System.nanoTime()}.tmp")
        try {
            FileOutputStream(temp).use { output ->
                output.write(bytes)
                output.flush()
            }
            if (!temp.renameTo(target)) {
                throw IOException("Cannot publish diagnostics report")
            }
            target.setLastModified(System.currentTimeMillis())
            return target
        } catch (e: Exception) {
            runCatching { temp.delete() }
            throw e
        }
    }

    private fun cleanupOldReports(now: Long) {
        val directory = File(context.cacheDir, DIAGNOSTICS_DIR)
        if (!directory.isDirectory) return
        val cutoff = now - REPORT_MAX_AGE_MS
        val entries = directory.listFiles() ?: return
        for (entry in entries) {
            if (REPORT_NAME.matches(entry.name) && entry.isFile && entry.lastModified() < cutoff) {
                runCatching { entry.delete() }
            }
        }
    }

    private fun scheduleDelete(file: File) {
        try {
            worker.execute { runCatching { file.delete() } }
        } catch (_: RejectedExecutionException) {
        }
    }

    companion object {
        private const val DIAGNOSTICS_DIR = "diagnostics"
        private const val MAX_REPORT_BYTES = 1024 * 1024
        private const val REPORT_MAX_AGE_MS = 24L * 60L * 60L * 1000L
        private val ID_PATTERN = Regex("[0-9a-f]{12}")
        private val REPORT_NAME = Regex("""\.?hialyth-diagnostics-[0-9a-f]{12}(\.zip|--?\d+\.(tmp|zip))""")
    }
}
