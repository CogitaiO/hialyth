package com.cogitaio.hialyth

import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.OperationCanceledException
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileNotFoundException
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.SynchronousQueue
import java.util.concurrent.ThreadFactory
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

private class DocumentFailure(val code: String, message: String) : Exception(message)
private class RequestStopped(val code: String) : Exception("Request stopped: $code")
private class IncompleteListingException : Exception("Document provider returned an incomplete listing")
private object Finished

/** Shared SAF channel. Requests have deadlines, cancellation and independent workers. */
class DocumentAccess(private val context: Context) : MethodChannel.MethodCallHandler {
    private val main = Handler(Looper.getMainLooper())
    private val activeCacheKeys = mutableSetOf<String>()
    private val requests = ConcurrentHashMap<Int, Request>()
    private val trackFiles = ConcurrentHashMap<Int, ParcelFileDescriptor>()
    private val closed = AtomicBoolean(false)
    private val nextRequestId = java.util.concurrent.atomic.AtomicInteger(0)

    // Queries never share a single worker with cache copies. Saturated pools
    // reject new work instead of queueing it past the caller's deadline.
    private val queryPool = newPool(4, 8)
    private val cachePool = newPool(2, 4)
    private val cacheLocks = Array(16) { Any() }
    private val cacheIndexLock = Any()

    companion object {
        private const val MAX_CACHE_BYTES = 512L * 1024 * 1024
        private const val STALE_TEMP_MS = 60L * 60L * 1000L
        private const val MAX_PENDING_REQUESTS = 64
        private const val EXTERNAL_STORAGE_AUTHORITY = "com.android.externalstorage.documents"
        private val VIDEO_EXTENSIONS = setOf("mkv", "mp4", "avi")

        private fun newPool(core: Int, max: Int): ThreadPoolExecutor {
            val factory = ThreadFactory { runnable ->
                Thread(runnable, "hialyth-documents").apply { isDaemon = true }
            }
            return ThreadPoolExecutor(
                core,
                max,
                15L,
                TimeUnit.SECONDS,
                SynchronousQueue<Runnable>(),
                factory,
                ThreadPoolExecutor.AbortPolicy(),
            )
        }
    }

    init {
        cachePool.execute {
            try {
                synchronized(cacheIndexLock) { trimCacheUnpinned(null) }
            } catch (_: Throwable) {
                // Startup cleanup must not prevent opening the library.
            }
        }
    }

    private inner class Request(val id: Int, val result: MethodChannel.Result) {
        private val signal = CancellationSignal()
        private var done = false
        private var cancelReason: String? = null
        private var timer: Runnable? = null

        @Synchronized
        fun arm(timeoutMs: Long) {
            if (done) return
            val task = Runnable { cancel("timeout", "Document operation timed out") }
            timer = task
            main.postDelayed(task, timeoutMs)
        }

        @Synchronized
        fun isActive(): Boolean = !done

        fun ensureActive() {
            if (!isActive()) throw RequestStopped(cancelReason ?: "unavailable")
        }

        fun signal(): CancellationSignal = signal

        /** A side-effectful result publishes and settles under one lock. */
        @Synchronized
        fun finish(action: () -> Any?): Any? {
            ensureActive()
            val value = action()
            done = true
            cleanupCallbacks()
            requests.remove(id)
            main.post {
                if (closed.get()) {
                    result.error("unavailable", "Document service is closed", null)
                } else {
                    result.success(value)
                }
            }
            return value
        }

        @Synchronized
        fun fail(code: String, message: String) {
            if (done) return
            done = true
            cancelReason = code
            cleanupCallbacks()
            runCatching { signal.cancel() }
            requests.remove(id)
            main.post {
                if (closed.get()) {
                    result.error("unavailable", "Document service is closed", null)
                } else {
                    result.error(code, message, null)
                }
            }
        }

        @Synchronized
        fun cancel(code: String, message: String): Boolean {
            if (done) return false
            done = true
            cancelReason = code
            cleanupCallbacks()
            runCatching { signal.cancel() }
            requests.remove(id)
            main.post {
                result.error(
                    if (closed.get()) "unavailable" else code,
                    if (closed.get()) "Document service is closed" else message,
                    null,
                )
            }
            return true
        }

        private fun cleanupCallbacks() {
            timer?.let { main.removeCallbacks(it) }
            timer = null
        }
    }

    fun close() {
        if (!closed.compareAndSet(false, true)) return
        val pending = requests.values.toList()
        requests.clear()
        for (request in pending) {
            request.cancel("unavailable", "Document service is closed")
        }
        for (id in trackFiles.keys) closeTrack(id)
        queryPool.shutdownNow()
        cachePool.shutdownNow()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (closed.get()) {
            result.error("unavailable", "Document service is closed", null)
            return
        }
        val method = call.method
        if (method == "closeTrack") {
            call.argument<Number>("requestId")?.toInt()?.let { closeTrack(it) }
            result.success(null)
            return
        }
        if (method == "cancel") {
            val id = call.argument<Number>("requestId")?.toInt()
            val target = if (id == null) null else requests[id]
            target?.cancel("cancelled", "Document operation cancelled")
            result.success(null)
            return
        }
        if (method !in SUPPORTED_METHODS) {
            result.notImplemented()
            return
        }
        val raw = call.argument<String>("uri")
        if (raw == null && method !in NO_URI_METHODS) {
            result.error("invalid_uri", "Missing document URI", null)
            return
        }
        val requestId = call.argument<Number>("requestId")?.toInt() ?: nextRequestId.incrementAndGet()
        if (requests.size >= MAX_PENDING_REQUESTS) {
            result.error("unavailable", "Document service is busy", null)
            return
        }
        val timeoutMs = call.argument<Number>("timeoutMs")?.toLong()?.coerceIn(100L, 300_000L)
            ?: defaultTimeout(method)
        val request = Request(requestId, result)
        if (requests.putIfAbsent(requestId, request) != null) {
            result.error("invalid_uri", "Duplicate document request", null)
            return
        }
        request.arm(timeoutMs)
        val pool = if (method in QUERY_METHODS) queryPool else cachePool
        try {
            pool.execute {
                try {
                    val value = dispatch(request, method, call, raw)
                    if (value !== Finished) {
                        request.finish { value }
                    }
                } catch (error: Throwable) {
                    if (error is RequestStopped || !request.isActive()) return@execute
                    val failure = if (
                        error is IllegalArgumentException &&
                        raw != null &&
                        isConfirmedMissingDocument(request, raw)
                    ) {
                        "missing" to "Selected document is missing"
                    } else {
                        classify(error)
                    }
                    if (request.isActive()) request.fail(failure.first, failure.second)
                }
            }
        } catch (_: RejectedExecutionException) {
            request.fail("unavailable", "Document service is busy")
        }
    }

    private fun dispatch(request: Request, method: String, call: MethodCall, raw: String?): Any? {
        if (method == "cancel") return Finished
        if (method == "setCachePins") {
            val keys = call.argument<List<String>>("keys") ?: emptyList()
            request.finish {
                synchronized(cacheIndexLock) {
                    request.ensureActive()
                    activeCacheKeys.clear()
                    activeCacheKeys.addAll(keys.map { safeCacheKey(it) })
                    null
                }
            }
            return Finished
        }
        if (method == "trimCache") {
            request.finish {
                synchronized(cacheIndexLock) {
                    request.ensureActive()
                    trimCacheUnpinned(null)
                    null
                }
            }
            return Finished
        }
        if (method == "clearCache") {
            request.finish {
                synchronized(cacheIndexLock) {
                    request.ensureActive()
                    clearCache()
                    null
                }
            }
            return Finished
        }
        val uri = parseContentUri(raw)
        return when (method) {
            "scan" -> scanTree(request, uri, videosOnly = true)
            "scanTree" -> scanTree(request, uri, videosOnly = false)
            "scanRelease" -> scanTree(request, uri, videosOnly = false, release = true)
            "openTrack" -> openTrack(request, uri)
            "exists" -> documentExists(request, uri)
            "checkPermission" -> hasTreeAccess(uri)
            "releasePermission" -> {
                request.finish {
                    if (hasTreeAccess(uri)) {
                        context.contentResolver.releasePersistableUriPermission(
                            uri,
                            Intent.FLAG_GRANT_READ_URI_PERMISSION,
                        )
                    }
                    null
                }
                Finished
            }
            "materialize" -> materialize(
                request,
                uri,
                call.argument<String>("cacheKey") ?: sha256(raw!!),
                call.argument<Boolean>("overwrite") ?: false,
            )
            "readBytes" -> readBytes(request, uri)
            else -> throw DocumentFailure("unsupported", "Unsupported document operation")
        }
    }

    private fun defaultTimeout(method: String): Long = when (method) {
        "scan", "scanTree", "materialize" -> 120_000L
        "readBytes", "clearCache", "trimCache", "setCachePins" -> 30_000L
        else -> 5_000L
    }

    private fun parseContentUri(raw: String?): Uri {
        if (raw.isNullOrBlank()) throw DocumentFailure("invalid_uri", "Missing document URI")
        val uri = try {
            Uri.parse(raw)
        } catch (_: Exception) {
            throw DocumentFailure("invalid_uri", "Invalid document URI")
        }
        if (uri.scheme != ContentResolver.SCHEME_CONTENT) {
            throw DocumentFailure("invalid_uri", "Document URI must use content scheme")
        }
        return uri
    }

    private fun classify(error: Throwable): Pair<String, String> = when (error) {
        is RequestStopped -> error.code to "Document operation stopped"
        is DocumentFailure -> error.code to (error.message ?: "Document operation failed")
        is SecurityException -> "access_denied" to "Document access denied"
        is FileNotFoundException -> "missing" to "Selected document is missing"
        is OperationCanceledException -> "cancelled" to "Document operation cancelled"
        is IncompleteListingException -> "incomplete" to "Folder listing is incomplete"
        is IllegalArgumentException -> "invalid_uri" to "Invalid document request"
        is UnsupportedOperationException -> "unsupported" to "Document operation is unsupported"
        is java.util.concurrent.TimeoutException -> "timeout" to "Document operation timed out"
        else -> "unavailable" to "Document provider is unavailable"
    }

    // Android 16 ExternalStorageProvider rejects a deleted tree document in
    // query() with IllegalArgumentException before FileNotFoundException crosses
    // Binder. Confirm absence from a complete listing of its parent instead of
    // trusting that exception type or provider message text.
    private fun isConfirmedMissingDocument(request: Request, raw: String): Boolean {
        return try {
            val uri = parseContentUri(raw)
            if (uri.authority != EXTERNAL_STORAGE_AUTHORITY ||
                !DocumentsContract.isTreeUri(uri)
            ) {
                return false
            }
            val docId = DocumentsContract.getDocumentId(uri)
            val colon = docId.indexOf(':')
            val separator = docId.lastIndexOf('/')
            if (colon < 1 || (separator >= 0 && separator <= colon)) return false
            val parentId = if (separator > colon) {
                docId.substring(0, separator)
            } else {
                docId.substring(0, colon + 1)
            }
            if (parentId == docId) return false
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(uri, parentId)
            val cursor = query(
                request,
                children,
                arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID),
            ) ?: return false
            cursor.use {
                checkListingComplete(it)
                while (it.moveToNext()) {
                    val childId = it.getString(0) ?: return false
                    if (childId == docId) return false
                }
            }
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun query(
        request: Request,
        uri: Uri,
        projection: Array<String>,
        selection: String? = null,
        selectionArgs: Array<String>? = null,
        sortOrder: String? = null,
    ): Cursor? {
        request.ensureActive()
        val cursor = context.contentResolver.query(
            uri,
            projection,
            selection,
            selectionArgs,
            sortOrder,
            request.signal(),
        )
        request.ensureActive()
        return cursor
    }

    private fun checkListingComplete(cursor: Cursor) {
        val extras = try {
            cursor.extras
        } catch (_: RuntimeException) {
            null
        } ?: return
        val loading = extras.getBoolean(DocumentsContract.EXTRA_LOADING, false)
        val error = extras.getString(DocumentsContract.EXTRA_ERROR)
        if (loading || !error.isNullOrBlank()) {
            throw IncompleteListingException()
        }
    }

    private fun documentExists(request: Request, uri: Uri): String {
        val cursor = query(
            request,
            uri,
            arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID),
        ) ?: throw DocumentFailure("unavailable", "Document provider returned no result")
        cursor.use {
            checkListingComplete(it)
            return if (it.moveToFirst()) "available" else "missing"
        }
    }

    private fun hasTreeAccess(tree: Uri): Boolean =
        DocumentsContract.isTreeUri(tree) &&
            context.contentResolver.persistedUriPermissions.any {
                it.uri == tree && it.isReadPermission
            }

    private fun isDescendantId(root: String, id: String): Boolean {
        val prefix = if (root.endsWith(":")) root else "$root/"
        if (!id.startsWith(prefix) || id.length <= prefix.length) return false
        val rest = id.substring(prefix.length)
        return rest.split('/').none { it.isBlank() || it == "." || it == ".." }
    }

    // Only ExternalStorageProvider has a known hierarchical ID format here.
    // Keep the original tree grant and query children through the provider.
    private fun releaseParent(document: Uri): String {
        if (document.authority != EXTERNAL_STORAGE_AUTHORITY || !DocumentsContract.isTreeUri(document)) {
            throw DocumentFailure("unsupported", "Unknown document hierarchy")
        }
        val root = DocumentsContract.getTreeDocumentId(document)
            ?: throw DocumentFailure("access_denied", "Missing release folder access")
        val grant = DocumentsContract.buildTreeDocumentUri(EXTERNAL_STORAGE_AUTHORITY, root)
        val id = DocumentsContract.getDocumentId(document)
            ?: throw DocumentFailure("access_denied", "Missing release folder access")
        if (!hasTreeAccess(grant) || !isDescendantId(root, id)) {
            throw DocumentFailure("access_denied", "Missing release folder access")
        }
        val slash = id.lastIndexOf('/')
        if (slash >= 0) return id.substring(0, slash)
        val colon = id.indexOf(':')
        if (colon < 0) throw DocumentFailure("access_denied", "Missing release folder access")
        return id.substring(0, colon + 1)
    }

    private fun closeTrack(id: Int) {
        trackFiles.remove(id)?.let { runCatching { it.close() } }
    }

    private fun openTrack(request: Request, uri: Uri): Any {
        if (!DocumentsContract.isTreeUri(uri)) {
            throw DocumentFailure("unsupported", "Not a tree document")
        }
        val root = DocumentsContract.getTreeDocumentId(uri)
            ?: throw DocumentFailure("access_denied", "Missing release folder access")
        val authority = uri.authority
            ?: throw DocumentFailure("invalid_uri", "Missing document authority")
        val grant = DocumentsContract.buildTreeDocumentUri(authority, root)
        if (!hasTreeAccess(grant)) {
            throw DocumentFailure("access_denied", "Missing release folder access")
        }
        if (authority == EXTERNAL_STORAGE_AUTHORITY) {
            val id = DocumentsContract.getDocumentId(uri)
                ?: throw DocumentFailure("access_denied", "Missing release folder access")
            if (!isDescendantId(root, id)) {
                throw DocumentFailure("access_denied", "Missing release folder access")
            }
        }
        val file = context.contentResolver.openFileDescriptor(uri, "r", request.signal())
            ?: throw DocumentFailure("unavailable", "Unable to open track")
        try {
            if (file.statSize <= 0) throw DocumentFailure("unsupported", "Not a regular track file")
            request.finish {
                if (closed.get()) throw RequestStopped("unavailable")
                trackFiles[request.id] = file
                file.fd
            }
        } catch (error: Throwable) {
            file.close()
            throw error
        }
        return Finished
    }

    private fun scanTree(request: Request, tree: Uri, videosOnly: Boolean, release: Boolean = false): Any {
        if (!DocumentsContract.isTreeUri(tree)) {
            throw DocumentFailure("invalid_uri", "Not a folder URI")
        }
        if (!release && !hasTreeAccess(tree)) {
            throw DocumentFailure("access_denied", "Persistent read access to the selected folder was not granted")
        }
        val rootId = if (release) releaseParent(tree) else DocumentsContract.getTreeDocumentId(tree)
            ?: throw IncompleteListingException()
        val rootName = if (videosOnly || release) null else queryDisplayName(request, tree, rootId)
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
            request.ensureActive()
            val (parentId, parentPath) = pending.removeFirst()
            if (!seen.add(parentId)) continue
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parentId)
            val cursor = query(request, children, columns)
                ?: throw DocumentFailure("unavailable", "Unable to read selected folder")
            cursor.use {
                checkListingComplete(it)
                while (it.moveToNext()) {
                    request.ensureActive()
                    val id = it.getString(0)?.takeIf { value -> value.isNotBlank() }
                        ?: throw IncompleteListingException()
                    val name = it.getString(1)?.takeIf { value -> value.isNotBlank() }
                        ?: throw IncompleteListingException()
                    val mime = it.getString(2)?.takeIf { value -> value.isNotBlank() }
                        ?: throw IncompleteListingException()
                    val isDirectory = mime == DocumentsContract.Document.MIME_TYPE_DIR
                    val expectedId = if (parentId.endsWith(":")) "$parentId$name" else "$parentId/$name"
                    if (release && (entries.size >= 4096 || name.contains('/') ||
                            name == "." || name == ".." || id != expectedId)) {
                        throw IncompleteListingException()
                    }
                    if (videosOnly) {
                        if (isDirectory) {
                            pending.add(id to "")
                        } else if (name.substringAfterLast('.', "").lowercase() in VIDEO_EXTENSIONS) {
                            entries.add(
                                mapOf(
                                    "name" to name,
                                    "uri" to DocumentsContract.buildDocumentUriUsingTree(tree, id).toString(),
                                ),
                            )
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
        request.ensureActive()
        return if (videosOnly) {
            mapOf("complete" to true, "entries" to entries)
        } else {
            mapOf("complete" to true, "name" to rootName, "entries" to entries)
        }
    }

    private fun queryDisplayName(request: Request, tree: Uri, documentId: String): String? {
        val uri = DocumentsContract.buildDocumentUriUsingTree(tree, documentId)
        return try {
            query(request, uri, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME))?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(0) else null
            }
        } catch (error: OperationCanceledException) {
            throw error
        } catch (error: SecurityException) {
            throw error
        } catch (error: RequestStopped) {
            throw error
        } catch (_: Exception) {
            null
        }
    }

    private fun materialize(request: Request, uri: Uri, cacheKey: String, overwrite: Boolean): Any {
        val safeKey = safeCacheKey(cacheKey)
        val lock = cacheLocks[(safeKey.hashCode() and Int.MAX_VALUE) % cacheLocks.size]
        synchronized(lock) {
            request.ensureActive()
            val directory = cacheDirectory()
            val target = File(directory, safeKey)
            val stampFile = File(directory, "$safeKey.stamp")
            val stamp = queryStamp(request, uri)
            if (!overwrite && target.exists() && target.length() > 0) {
                if (stamp != null) {
                    val cachedStamp = synchronized(cacheIndexLock) {
                        readStamp(stampFile)
                    }
                    if (cachedStamp == stamp) {
                        request.finish {
                            target.setLastModified(System.currentTimeMillis())
                            target.absolutePath
                        }
                        return Finished
                    }
                }
            }
            val token = "${request.id}-${System.nanoTime()}"
            val temp = File(directory, ".$safeKey-$token.part")
            try {
                val input = context.contentResolver.openInputStream(uri)
                    ?: throw DocumentFailure("unavailable", "Unable to open the selected file")
                input.use { source ->
                    temp.outputStream().use { destination ->
                        val buffer = ByteArray(64 * 1024)
                        while (true) {
                            request.ensureActive()
                            val count = source.read(buffer)
                            if (count < 0) break
                            if (count > 0) destination.write(buffer, 0, count)
                        }
                        destination.flush()
                    }
                }
                request.ensureActive()
                request.finish {
                    synchronized(cacheIndexLock) {
                        request.ensureActive()
                        publishCacheFile(directory, temp, target, stampFile, stamp)
                        target.setLastModified(System.currentTimeMillis())
                        trimCacheUnpinned(safeKey)
                        target.absolutePath
                    }
                }
                return Finished
            } finally {
                if (temp.exists()) temp.delete()
            }
        }
    }

    private fun publishCacheFile(
        directory: File,
        temp: File,
        target: File,
        stampFile: File,
        stamp: String?,
    ) {
        val backup = File(directory, ".${target.name}-${System.nanoTime()}.bak")
        if (target.exists()) {
            // POSIX rename replaces atomically. Keep a fallback that never
            // destroys the last copy when publication fails.
            if (!temp.renameTo(target)) {
                if (!target.renameTo(backup)) {
                    throw DocumentFailure("write_rejected", "Unable to replace cached document")
                }
                if (!temp.renameTo(target)) {
                    runCatching { backup.renameTo(target) }
                    throw DocumentFailure("write_rejected", "Unable to publish cached document")
                }
                backup.delete()
            }
        } else if (!temp.renameTo(target)) {
            throw DocumentFailure("write_rejected", "Unable to publish cached document")
        }
        val stampTemp = File(directory, ".${stampFile.name}-${System.nanoTime()}.part")
        if (stamp != null) {
            try {
                stampTemp.writeText(stamp)
                if (stampFile.exists() && !stampFile.delete()) {
                    throw DocumentFailure("write_rejected", "Unable to replace document stamp")
                }
                if (!stampTemp.renameTo(stampFile)) {
                    throw DocumentFailure("write_rejected", "Unable to publish document stamp")
                }
            } catch (_: Exception) {
                stampTemp.delete()
                stampFile.delete()
            }
        } else {
            runCatching { stampFile.delete() }
        }
    }

    private fun readStamp(stampFile: File): String? = try {
        if (stampFile.exists()) stampFile.readText() else null
    } catch (_: Exception) {
        null
    }

    private fun queryStamp(request: Request, uri: Uri): String? {
        return try {
            val cursor = query(
                request,
                uri,
                arrayOf(
                    DocumentsContract.Document.COLUMN_SIZE,
                    DocumentsContract.Document.COLUMN_LAST_MODIFIED,
                ),
            ) ?: return null
            cursor.use {
                checkListingComplete(it)
                if (!it.moveToFirst()) return null
                val size = if (it.isNull(0)) "" else it.getLong(0).toString()
                val modified = if (it.isNull(1)) "" else it.getLong(1).toString()
                val value = "$size:$modified"
                if (value == ":") null else value
            }
        } catch (error: RequestStopped) {
            throw error
        } catch (error: OperationCanceledException) {
            throw error
        } catch (error: SecurityException) {
            throw error
        } catch (_: Exception) {
            // Unknown freshness must force a fresh copy, never reuse old data.
            null
        }
    }

    private fun readBytes(request: Request, uri: Uri): ByteArray {
        // Bound the actual stream even when the provider omits or changes SIZE.
        val maxImageBytes = 16 * 1024 * 1024
        val input = context.contentResolver.openInputStream(uri)
            ?: throw DocumentFailure("unavailable", "Unable to open the selected document")
        input.use { source ->
            val output = ByteArrayOutputStream()
            val buffer = ByteArray(64 * 1024)
            while (true) {
                request.ensureActive()
                val count = source.read(buffer)
                if (count < 0) break
                if (count > maxImageBytes - output.size()) {
                    throw DocumentFailure("image_too_large", "Image exceeds the read limit")
                }
                if (count > 0) output.write(buffer, 0, count)
            }
            request.ensureActive()
            return output.toByteArray().also { request.ensureActive() }
        }
    }

    private fun cacheDirectory(): File =
        File(context.cacheDir, "manga_cache").apply {
            if (!exists() && !mkdirs() && !isDirectory) {
                throw DocumentFailure("write_rejected", "Unable to create cache directory")
            }
        }

    private fun safeCacheKey(cacheKey: String): String =
        if (Regex("[A-Za-z0-9._-]{1,160}").matches(cacheKey)) cacheKey else sha256(cacheKey)

    private fun isTransient(name: String): Boolean =
        name.endsWith(".tmp") || name.endsWith(".part") || name.endsWith(".bak")

    private fun clearCache() {
        val directory = File(context.cacheDir, "manga_cache")
        if (directory.exists()) {
            val entries = directory.listFiles()
                ?: throw DocumentFailure("write_rejected", "Cannot list archive cache")
            for (entry in entries) {
                if (!entry.deleteRecursively()) {
                    throw DocumentFailure("write_rejected", "Cannot delete cached archive")
                }
            }
        }
        activeCacheKeys.clear()
    }

    private fun trimCacheUnpinned(protectedKey: String?) {
        val directory = File(context.cacheDir, "manga_cache")
        if (!directory.exists()) return
        val files = directory.listFiles()?.filter { it.isFile } ?: return
        val now = System.currentTimeMillis()
        var total = 0L
        for (file in files) {
            when {
                isTransient(file.name) -> {
                    if (now - file.lastModified() > STALE_TEMP_MS) file.delete()
                }
                !file.name.endsWith(".stamp") -> total += file.length()
            }
        }
        val candidates = files
            .filter {
                !isTransient(it.name) &&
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

    private fun sha256(value: String): String =
        MessageDigest.getInstance("SHA-256")
            .digest(value.toByteArray())
            .joinToString("") { "%02x".format(it) }

    private val SUPPORTED_METHODS = setOf(
        "scanRelease",
        "openTrack",
        "scan",
        "scanTree",
        "exists",
        "checkPermission",
        "releasePermission",
        "materialize",
        "readBytes",
        "setCachePins",
        "trimCache",
        "clearCache",
    )
    private val QUERY_METHODS = setOf("scan", "scanTree", "scanRelease", "openTrack", "exists", "checkPermission", "releasePermission")
    private val NO_URI_METHODS = setOf("setCachePins", "trimCache", "clearCache")
}
