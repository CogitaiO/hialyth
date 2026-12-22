package com.example.nekaido_pre

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors

/**
 * SAF access for the local manga reader: scans a selected tree and copies
 * individual documents (cover/page images or archives) into the app cache.
 */
class MangaDocuments(private val context: Context) : MethodChannel.MethodCallHandler {
    private val executor = Executors.newSingleThreadExecutor()
    private val activeCacheKeys = mutableSetOf<String>()

    companion object {
        private const val MAX_CACHE_BYTES = 512L * 1024 * 1024
    }

    init {
        executor.execute {
            cleanupTempFiles()
            trimCacheUnpinned(null)
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val method = call.method
        if (method !in setOf("scanTree", "materialize", "readBytes", "setCachePins", "trimCache")) {
            result.notImplemented()
            return
        }
        val raw = call.argument<String>("uri")
        if (method != "setCachePins" && method != "trimCache" && raw == null) {
            result.error("invalid_uri", "Missing document URI", null)
            return
        }
        val cacheKey = call.argument<String>("cacheKey")
        val overwrite = call.argument<Boolean>("overwrite") ?: false
        val keys = call.argument<List<String>>("keys") ?: emptyList()
        executor.execute {
            try {
                val value: Any? = when (method) {
                    "scanTree" -> scanTree(Uri.parse(raw!!))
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
                    else -> null
                }
                Handler(Looper.getMainLooper()).post { result.success(value) }
            } catch (e: Exception) {
                Handler(Looper.getMainLooper()).post {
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

    private fun requireTreeAccess(tree: Uri) {
        require(DocumentsContract.isTreeUri(tree)) { "Not a folder URI" }
        check(context.contentResolver.persistedUriPermissions.any { it.uri == tree && it.isReadPermission }) {
            "Persistent read access to the selected folder was not granted"
        }
    }

    private fun scanTree(tree: Uri): Map<String, Any> {
        requireTreeAccess(tree)
        val rootId = DocumentsContract.getTreeDocumentId(tree)
        val rootName = queryDisplayName(tree, rootId)
            ?.takeIf { it.isNotBlank() }
            ?: rootId.substringAfterLast('/').substringAfterLast(':')
        val entries = mutableListOf<Map<String, Any>>()
        val pending = ArrayDeque<Pair<String, String>>()
        pending.add(rootId to "")
        val seen = mutableSetOf<String>()
        val columns = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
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
                    val relative = if (parentPath.isEmpty()) name else "$parentPath/$name"
                    val isDirectory = mime == DocumentsContract.Document.MIME_TYPE_DIR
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
        return mapOf("name" to rootName, "entries" to entries)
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
