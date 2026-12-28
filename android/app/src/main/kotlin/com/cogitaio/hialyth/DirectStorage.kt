package com.cogitaio.hialyth

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.storage.StorageManager
import android.provider.DocumentsContract
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.file.Files
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

/** Direct Android access is limited to roots selected through the system picker. */
class DirectStorage(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private val context = activity.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val worker = ThreadPoolExecutor(
        0, 1, 15, TimeUnit.SECONDS, ArrayBlockingQueue(16),
    )
    private var pending: MethodChannel.Result? = null

    private companion object {
        const val REQUEST_CODE = 0x4853
        const val AUTHORITY = "com.android.externalstorage.documents"
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(when {
                Build.VERSION.SDK_INT < Build.VERSION_CODES.R -> "unsupported"
                granted() -> "granted"
                else -> "available"
            })
            "request" -> requestAccess(result)
            "resolve" -> {
                val uri = call.argument<String>("uri")
                runWorker(result) { uri?.let { resolve(Uri.parse(it)) } }
            }
            "validate" -> {
                val path = call.argument<String>("path")
                runWorker(result) { path?.let { validate(it) } }
            }
            else -> result.notImplemented()
        }
    }

    private fun granted() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
        Environment.isExternalStorageManager()

    private fun requestAccess(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R || pending != null || granted()) {
            result.success(granted())
            return
        }
        pending = result
        val uri = Uri.parse("package:${context.packageName}")
        if (!launch(Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, uri)) &&
            !launch(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))) {
            pending = null
            result.success(false)
        }
    }

    private fun launch(intent: Intent): Boolean = try {
        @Suppress("DEPRECATION")
        activity.startActivityForResult(intent, REQUEST_CODE)
        true
    } catch (_: RuntimeException) {
        false
    }

    fun onActivityResult(requestCode: Int): Boolean {
        if (requestCode != REQUEST_CODE) return false
        val result = pending
        pending = null
        // Settings does not return the permission decision in resultCode.
        result?.success(granted())
        return true
    }

    fun close() {
        pending?.success(false)
        pending = null
        worker.shutdownNow()
    }

    private fun runWorker(result: MethodChannel.Result, work: () -> Any?) {
        try {
            worker.execute {
                val value = try {
                    work()
                } catch (_: Exception) {
                    null
                }
                main.post { if (!worker.isShutdown) result.success(value) }
            }
        } catch (_: RejectedExecutionException) {
            result.error("unavailable", "Storage check unavailable", null)
        }
    }

    // Map only a known provider's tree ID, never a generic content URI. This
    // computes an alias before requesting permission; it authorizes no reads.
    private fun resolve(uri: Uri): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R ||
            uri.scheme != "content" || uri.encodedAuthority != AUTHORITY ||
            uri.encodedQuery != null || uri.encodedFragment != null) return null
        val encoded = uri.encodedPath ?: return null
        if (!encoded.startsWith("/tree/") || '/' in encoded.drop(6) ||
            !DocumentsContract.isTreeUri(uri)) return null
        val id = DocumentsContract.getTreeDocumentId(uri)
        val volumeId = id.substringBefore(':')
        val relative = id.substringAfter(':', "")
        // Never promote an entire volume to a recursive library scan.
        if (volumeId.isEmpty() || relative.split('/').any { it.isEmpty() || it == "." || it == ".." } ||
            relative.any { it == '\\' || it.isISOControl() }) return null
        val storage = context.getSystemService(StorageManager::class.java)
        val volume = storage.storageVolumes.singleOrNull {
            if (it.isPrimary) volumeId == "primary" else volumeId.equals(it.uuid, ignoreCase = true)
        } ?: return null
        if (volume.state != Environment.MEDIA_MOUNTED &&
            volume.state != Environment.MEDIA_MOUNTED_READ_ONLY) return null
        val root = volume.directory ?: return null
        if (!root.isAbsolute || root.parent == null) return null
        return File(root, relative).path
    }

    private fun validate(path: String): String {
        if (!granted()) return "access_denied"
        val file = File(path)
        if (!file.isAbsolute || file.canonicalPath != path || !file.isDirectory) {
            return "unavailable"
        }
        val selected = context.contentResolver.persistedUriPermissions.any {
            it.isReadPermission && resolve(it.uri) == path
        }
        // A missing tree grant can be restored by picking this folder again.
        if (!selected) return "access_denied"
        // Verify even an empty directory without copying its entire listing.
        Files.newDirectoryStream(file.toPath()).use { it.iterator().hasNext() }
        return if (granted()) "available" else "access_denied"
    }
}
