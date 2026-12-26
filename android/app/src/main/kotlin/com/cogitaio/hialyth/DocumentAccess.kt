package com.cogitaio.hialyth

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors

/** Shared SAF channel. Large archive copies must not block video playback checks. */
class DocumentAccess(private val context: Context) : MethodChannel.MethodCallHandler {
    private val videoWorker = Executors.newSingleThreadExecutor()
    private val cacheWorker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val activeCacheKeys = mutableSetOf<String>()

    companion object {
        private const val MAX_CACHE_BYTES = 512L * 1024 * 1024
        private val VIDEO_EXTENSIONS = setOf("mkv", "mp4", "avi")
    }

    init {
        cacheWorker.execute {
            cleanupTempFiles()
            trimCacheUnpinned(null)
        }
    }

    fun close() {
        videoWorker.shutdown()
        cacheWorker.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val method = call.method
        val worker = when (method) {
            "scan", "exists", "checkPermission", "releasePermission" -> videoWorker
            "scanTree", "materialize", "readBytes", "setCachePins", "trimCache", "clearCache" -> cacheWorker
            else -> return result.notImplemented()
        }
        val raw = call.argument<String>("uri")
        if (method != "setCachePins" && method != "trimCache" && method != "clearCache" && raw == null) {
            result.error("invalid_uri", "Missing document URI", null)
            return
        }
        val cacheKey = call.argument<String>("cacheKey")
        val overwrite = call.argument<Boolean>("overwrite") ?: false
        val keys = call.argument<List<String>>("keys") ?: emptyList()
        worker.execute {
            try {
                val value: Any? = when (method) {
                    "scan" -> scanTree(Uri.parse(raw!!), videosOnly = true)
                    "scanTree" -> scanTree(Uri.parse(raw!!), videosOnly = false)
                    "exists" -> documentExists(Uri.parse(raw!!))
                    "checkPermission" -> hasTreeAccess(Uri.parse(raw!!))
                    "releasePermission" -> {
                        val tree = Uri.parse(raw!!)
                        if (hasTreeAccess(tree)) {
                            context.contentResolver.releasePersistableUriPermission(
                                tree, Intent.FLAG_GRANT_READ_URI_PERMISSION
                            )
                        }
                        null
                    }
                    "materialize" -> materialize(
                        Uri.parse(raw!!),
                        cacheKey ?: sha256(raw!!),
                        overwrite,
                    )
                    "readBytes" -> readBytes(Uri.parse(raw!!))
                    "setCachePins" -> {
                        activeCacheKeys.clear()
                        activeCacheKeys.addAll(keys.map { safeCacheKey(it) })
                        null
                    }
                    "trimCache" -> {
                        trimCacheUnpinned(null)
                        null
                    }
                    "clearCache" -> {
                        clearCache()
                        null
                    }
                    else -> null
                }
                main.post { result.success(value) }
            } catch (e: Exception) {
                main.post {
                    result.error("document_access", e.message ?: "Unable to access document", null)
                }
            }
        }
    }

    private fun cacheDirectory(): File =
        File(context.cacheDir, "manga_cache").apply { mkdirs() }

    private fun safeCacheKey(cacheKey: String): String =
        if (Regex("[A-Za-z0-9._-]{1,160}").matches(cacheKey)) cacheKey else sha256(cacheKey)

    private fun cleanupTempFiles() {
        val directory = File(context.cacheDir, "manga_cache")
        if (!directory.exists()) return
        directory.listFiles()?.forEach { file ->
            if (file.isFile && file.name.endsWith(".tmp")) {
                file.delete()
            }
        }
    }

    private fun clearCache() {
        val directory = File(context.cacheDir, "manga_cache")
        if (directory.exists()) {
            val entries = checkNotNull(directory.listFiles()) { "Cannot list archive cache" }
            for (entry in entries) {
                check(entry.deleteRecursively()) { "Cannot delete cached archive" }
            }
        }
        activeCacheKeys.clear()
    }

    private fun trimCacheUnpinned(protectedKey: String?) {
        val directory = File(context.cacheDir, "manga_cache")
        if (!directory.exists()) return
        val files = directory.listFiles()?.filter { it.isFile } ?: return
        var total = 0L
        for (file in files) {
            when {
                file.name.endsWith(".tmp") -> file.delete()
                !file.name.endsWith(".stamp") -> total += file.length()
            }
        }
        val candidates = files
            .filter {
                !it.name.endsWith(".tmp") &&
                    !it.name.endsWith(".stamp") &&
                    it.name != protectedKey &&
                    it.name !in activeCacheKeys
            }
            .sortedBy { it.lastModified() }
        for (file in candidates) {
            if (total <= MAX_CACHE_BYTES) break
            val length = file.length()
            if (file.delete()) {
                total -= length
                File(directory, "${file.name}.stamp").delete()
            }
        }
        files.filter { it.name.endsWith(".stamp") }.forEach { stamp ->
            val target = File(directory, stamp.name.removeSuffix(".stamp"))
            if (!target.exists()) stamp.delete()
        }
    }

    private fun readBytes(uri: Uri): ByteArray {
        val input = context.contentResolver.openInputStream(uri)
            ?: throw IllegalStateException("Unable to open the selected document")
        input.use { return it.readBytes() }
    }

    private fun documentExists(uri: Uri): Boolean =
        context.contentResolver.query(
            uri, arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID), null, null, null
        ).use { it != null && it.moveToFirst() }

    private fun hasTreeAccess(tree: Uri): Boolean =
        DocumentsContract.isTreeUri(tree) &&
            context.contentResolver.persistedUriPermissions.any { it.uri == tree && it.isReadPermission }

    private fun scanTree(tree: Uri, videosOnly: Boolean): Any {
        require(DocumentsContract.isTreeUri(tree)) { "Not a folder URI" }
        check(hasTreeAccess(tree)) {
            "Persistent read access to the selected folder was not granted"
        }
        val rootId = DocumentsContract.getTreeDocumentId(tree)
        val rootName = if (videosOnly) null else queryDisplayName(tree, rootId)
            ?.takeIf { it.isNotBlank() }
            ?: rootId.substringAfterLast('/').substringAfterLast(':')
        val entries = mutableListOf<Map<String, Any>>()
        val pending = ArrayDeque<Pair<String, String>>()
        pending.add(rootId to "")
        val seen = mutableSetOf<String>()
        val basic = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
        )
        val columns = if (videosOnly) basic else basic + arrayOf(
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        while (pending.isNotEmpty()) {
            val (parentId, parentPath) = pending.removeFirst()
            if (!seen.add(parentId)) continue
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parentId)
            val cursor = context.contentResolver.query(children, columns, null, null, null)
                ?: throw IllegalStateException("Unable to read selected folder")
            cursor.use {
                while (it.moveToNext()) {
                    val id = it.getString(0) ?: throw IllegalStateException("Missing document ID")
                    val name = it.getString(1) ?: throw IllegalStateException("Missing document name")
                    val mime = it.getString(2)
                    val isDirectory = mime == DocumentsContract.Document.MIME_TYPE_DIR
                    if (videosOnly) {
                        if (isDirectory) {
                            pending.add(id to "")
                        } else if (name.substringAfterLast('.', "").lowercase() in VIDEO_EXTENSIONS) {
                            entries.add(mapOf(
                                "name" to name,
                                "uri" to DocumentsContract.buildDocumentUriUsingTree(tree, id).toString(),
                            ))
                        }
                        continue
                    }
                    val relative = if (parentPath.isEmpty()) name else "$parentPath/$name"
                    val entry = mutableMapOf<String, Any>(
                        "relativePath" to relative,
                        "name" to name,
                        "isDirectory" to isDirectory,
                        "uri" to DocumentsContract.buildDocumentUriUsingTree(tree, id).toString(),
                    )
                    if (!isDirectory) {
                        if (!it.isNull(3)) entry["size"] = it.getLong(3)
                        if (!it.isNull(4)) entry["lastModified"] = it.getLong(4)
                    }
                    entries.add(entry)
                    if (isDirectory) pending.add(id to relative)
                }
            }
        }
        return if (videosOnly) entries else mapOf("name" to rootName, "entries" to entries)
    }

    private fun queryDisplayName(tree: Uri, documentId: String): String? {
        val uri = DocumentsContract.buildDocumentUriUsingTree(tree, documentId)
        return runCatching {
            context.contentResolver.query(
                uri,
                arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME),
                null,
                null,
                null,
            )?.use { cursor -> if (cursor.moveToFirst()) cursor.getString(0) else null }
        }.getOrNull()
    }

    private fun materialize(uri: Uri, cacheKey: String, overwrite: Boolean): String {
        val safeKey = safeCacheKey(cacheKey)
        val directory = cacheDirectory()
        val target = File(directory, safeKey)
        val stampFile = File(directory, "$safeKey.stamp")
        val stamp = queryStamp(uri)
        if (!overwrite && target.exists() && target.length() > 0) {
            if (stamp == null) {
                target.setLastModified(System.currentTimeMillis())
                return target.absolutePath
            }
            val cachedStamp = runCatching {
                if (stampFile.exists()) stampFile.readText() else null
            }.getOrNull()
            if (cachedStamp == stamp) {
                target.setLastModified(System.currentTimeMillis())
                return target.absolutePath
            }
        }
        val temp = File(directory, "$safeKey.tmp")
        try {
            val input = context.contentResolver.openInputStream(uri)
                ?: throw IllegalStateException("Unable to open the selected file")
            input.use { source ->
                temp.outputStream().use { destination -> source.copyTo(destination) }
            }
            if (target.exists()) target.delete()
            if (!temp.renameTo(target)) {
                temp.copyTo(target, overwrite = true)
                temp.delete()
            }
            if (stamp != null) {
                runCatching { stampFile.writeText(stamp) }
            } else {
                runCatching { stampFile.delete() }
            }
            target.setLastModified(System.currentTimeMillis())
            trimCacheUnpinned(safeKey)
            return target.absolutePath
        } catch (e: Exception) {
            temp.delete()
            throw e
        }
    }

    private fun queryStamp(uri: Uri): String? = runCatching {
        context.contentResolver.query(
            uri,
            arrayOf(
                DocumentsContract.Document.COLUMN_SIZE,
                DocumentsContract.Document.COLUMN_LAST_MODIFIED,
            ),
            null,
            null,
            null,
        )?.use { cursor ->
            if (!cursor.moveToFirst()) return@use null
            val size = if (cursor.isNull(0)) "" else cursor.getLong(0).toString()
            val modified = if (cursor.isNull(1)) "" else cursor.getLong(1).toString()
            val value = "$size:$modified"
            if (value == ":") null else value
        }
    }.getOrNull()

    private fun sha256(value: String): String =
        MessageDigest.getInstance("SHA-256")
            .digest(value.toByteArray())
            .joinToString("") { "%02x".format(it) }
}
