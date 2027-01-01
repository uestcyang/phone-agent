package org.phoneagent.app

import android.content.ContentResolver
import android.content.ContentValues
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import android.provider.MediaStore
import java.io.File
import java.net.HttpURLConnection
import java.net.Proxy
import java.net.URI
import java.util.concurrent.Executors

/** Keep bearer credentials on the authenticated request, never in a system download job. */
internal object AttachmentDownload {
    private const val LIMIT = 16L * 1024 * 1024
    private val path = Regex("^(/agents/agent_a(/_upload)?)?/upload/[0-9]{8}/[a-f0-9]{32}_[A-Za-z0-9._-]+$")
    val worker = Executors.newSingleThreadExecutor()

    fun fetch(url: String, token: String, cache: File): File {
        val uri = URI(url)
        val host = requireNotNull(uri.host)
        val local = uri.scheme == "http" && host in setOf("localhost", "127.0.0.1")
        require(local || uri.scheme == "https")
        require(uri.rawUserInfo == null && uri.rawQuery == null && uri.rawFragment == null)
        require(path.matches(uri.rawPath.orEmpty()) && token.length in 1..4096 && token.all { it.code in 33..126 })
        val endpoint = uri.toURL()
        val conn = (if (local) endpoint.openConnection(Proxy.NO_PROXY) else endpoint.openConnection()) as HttpURLConnection
        try {
            conn.requestMethod = "GET"
            conn.instanceFollowRedirects = false
            conn.useCaches = false
            conn.connectTimeout = 12_000
            conn.readTimeout = 25_000
            conn.setRequestProperty("Accept-Encoding", "identity")
            conn.setRequestProperty("Authorization", "Bearer $token")
            require(conn.responseCode == 200)
            val length = conn.getHeaderField("Content-Length")?.let { it.toLong() }
            require(length == null || length in 0L..LIMIT)
            val tmp = File.createTempFile("attachment-", ".part", cache)
            try {
                val deadline = SystemClock.elapsedRealtime() + 300_000L
                var written = 0L
                conn.inputStream.use { input ->
                    tmp.outputStream().use { out ->
                        val buffer = ByteArray(32 * 1024)
                        while (true) {
                            val n = input.read(buffer)
                            if (n == -1) break
                            written += n
                            require(written <= LIMIT && SystemClock.elapsedRealtime() < deadline)
                            out.write(buffer, 0, n)
                        }
                    }
                }
                require(length == null || written == length)
                return tmp
            } catch (e: Exception) {
                tmp.delete()
                throw e
            }
        } finally {
            conn.disconnect()
        }
    }

    fun copy(resolver: ContentResolver, file: File, target: Uri) {
        require(target.scheme == ContentResolver.SCHEME_CONTENT)
        checkNotNull(resolver.openOutputStream(target, "w")).use { output ->
            file.inputStream().use { input -> input.copyTo(output) }
        }
    }

    @androidx.annotation.RequiresApi(Build.VERSION_CODES.Q)
    fun publish(resolver: ContentResolver, file: File, name: String) {
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, "application/octet-stream")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = checkNotNull(resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values))
        try {
            copy(resolver, file, uri)
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            check(resolver.update(uri, values, null, null) == 1)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
    }
}
