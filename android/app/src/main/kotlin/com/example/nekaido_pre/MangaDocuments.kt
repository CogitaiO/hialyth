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

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "scanTree" && call.method != "materialize") {
            result.notImplemented()
            return
        }
        val raw = call.argument<String>("uri")
        if (raw == null) {
            result.error("invalid_uri", "Missing document URI", null)
            return
        }
        val method = call.method
        val cacheKey = call.argument<String>("cacheKey")
        val overwrite = call.argument<Boolean>("overwrite") ?: false
        executor.execute {
            try {
                val uri = Uri.parse(raw)
                val value: Any = when (method) {
                    "scanTree" -> scanTree(uri)
                    else -> materialize(uri, cacheKey ?: sha256(raw), overwrite)
                }
                Handler(Looper.getMainLooper()).post { result.success(value) }
            } catch (e: Exception) {
                Handler(Looper.getMainLooper()).post {
                    result.error("document_access", e.message ?: "Unable to access document", null)
                }
            }
        }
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
        val safeKey = if (Regex("[A-Za-z0-9._-]{1,160}").matches(cacheKey)) cacheKey else sha256(cacheKey)
        val directory = File(context.cacheDir, "manga_cache").apply { mkdirs() }
        val target = File(directory, safeKey)
        val stampFile = File(directory, "$safeKey.stamp")
        val stamp = queryStamp(uri)
        if (!overwrite && target.exists() && target.length() > 0) {
            if (stamp == null) return target.absolutePath
            val cachedStamp = runCatching {
                if (stampFile.exists()) stampFile.readText() else null
            }.getOrNull()
            if (cachedStamp == stamp) return target.absolutePath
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
