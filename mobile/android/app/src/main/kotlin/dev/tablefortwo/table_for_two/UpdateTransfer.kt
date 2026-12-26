package dev.tablefortwo.table_for_two

import android.content.Context
import android.net.ConnectivityManager
import java.io.*
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong

/** Each range owns a distinct file. Never assume a sparse file is complete. */
class UpdateTransfer(
    private val context: Context,
    val code: Int,
    val size: Long,
    val digest: String,
    private val url: URL,
    private val bearer: String,
    private val allowMetered: Boolean
) {
    private val directory = File(context.cacheDir, "updates").apply { mkdirs() }
    private val network = context.getSystemService(ConnectivityManager::class.java)
    private val prefix = "$code.$digest"
    private val single = File(directory, "$prefix.part")
    private val parts = List(4) { File(directory, "$prefix.$it.chunk") }
    val bytes = AtomicLong()
    @Volatile var paused = false
    @Volatile var fallback = false
    @Volatile var verifying = false
    private class RangeUnsupported : IOException()

    private fun checkActive(parallel: Boolean) {
        if (paused || parallel && fallback) throw InterruptedIOException()
        if (!allowMetered && network.activeNetwork != null && network.isActiveNetworkMetered) {
            paused = true
            throw InterruptedIOException()
        }
    }

    private fun fetch(file: File, start: Long, end: Long, parallel: Boolean) {
        val length = end - start + 1
        if (file.length() > length) check(file.delete())
        bytes.addAndGet(file.length())
        repeat(3) { attempt ->
            checkActive(parallel)
            val saved = file.length()
            if (saved == length) return
            val connection = url.openConnection() as HttpURLConnection
            try {
                connection.instanceFollowRedirects = false
                connection.connectTimeout = 12000
                connection.readTimeout = 15000
                connection.setRequestProperty("Authorization", "Bearer $bearer")
                connection.setRequestProperty("Accept-Encoding", "identity")
                val offset = start + saved
                if (parallel || saved > 0) connection.setRequestProperty("Range", "bytes=$offset-$end")
                val append = when (connection.responseCode) {
                    206 -> {
                        if (connection.getHeaderField("Content-Range") != "bytes $offset-$end/$size")
                            throw RangeUnsupported()
                        true
                    }
                    200 -> {
                        if (parallel) throw RangeUnsupported()
                        bytes.addAndGet(-saved)
                        false
                    }
                    in 500..599 -> throw IOException()
                    else -> error("Unexpected response")
                }
                var remaining = length - if (append) saved else 0
                connection.inputStream.buffered().use { input ->
                    FileOutputStream(file, append).use { output ->
                        val buffer = ByteArray(65536)
                        while (remaining > 0) {
                            checkActive(parallel)
                            val n = input.read(buffer, 0, minOf(buffer.size.toLong(), remaining).toInt())
                            if (n < 0) throw EOFException()
                            output.write(buffer, 0, n)
                            remaining -= n
                            bytes.addAndGet(n.toLong())
                        }
                    }
                }
                return
            } catch (e: IOException) {
                checkActive(parallel)
                if (attempt == 2 || e is RangeUnsupported) throw e
                Thread.sleep(750L shl attempt)
            } finally {
                connection.disconnect()
            }
        }
    }

    private fun ranges() {
        val executor = Executors.newFixedThreadPool(parts.size)
        try {
            val tasks = parts.mapIndexed { i, file ->
                executor.submit {
                    try {
                        fetch(file, size * i / 4, size * (i + 1) / 4 - 1, true)
                    } catch (e: IOException) {
                        if (!paused) fallback = true
                        throw e
                    }
                }
            }
            executor.shutdown()
            for (task in tasks) task.get()
        } catch (e: Exception) {
            if (!fallback || paused) throw e
        } finally {
            executor.shutdown()
            // Wait for all writers before reusing or deleting partial files.
            executor.awaitTermination(Long.MAX_VALUE, TimeUnit.NANOSECONDS)
        }
    }

    fun run() {
        if (size >= 1024 * 1024 && !single.exists()) ranges() else fallback = true
        if (fallback) {
            checkActive(false)
            parts.forEach { it.delete() }
            bytes.set(0)
            fetch(single, 0, size - 1, false)
        }
        checkActive(false)
        verifying = true
        val source = if (fallback) listOf(single) else parts
        val hash = MessageDigest.getInstance("SHA-256")
        val tmp = File(directory, "$prefix.join")
        try {
            java.security.DigestOutputStream(tmp.outputStream(), hash).use { output ->
                for (file in source) file.inputStream().use { it.copyTo(output, 65536) }
            }
            if (tmp.length() != size || hash.digest().joinToString("") { "%02x".format(it) } != digest) {
                source.forEach { it.delete() }
                bytes.set(0)
                error("Digest mismatch")
            }
            if (paused) throw InterruptedIOException()
            check(tmp.renameTo(File(directory, "$code.apk")))
            source.forEach { it.delete() }
        } finally {
            tmp.delete()
        }
    }
}
