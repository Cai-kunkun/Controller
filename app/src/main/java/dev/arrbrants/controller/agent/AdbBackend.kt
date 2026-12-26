package dev.arrbrants.controller.agent

import android.content.Context
import android.os.Build
import io.github.muntashirakon.adb.android.AndroidUtils
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import java.util.concurrent.ConcurrentHashMap
import java.util.UUID

/** Executes shell commands through ADB wireless debugging (LibADB). */
object AdbBackend {

    @Volatile private var connected = false
    @Volatile private var manager: AdbManager? = null
    private data class Active(val stream: io.github.muntashirakon.adb.AdbStream, val future: java.util.concurrent.Future<*>)
    private val active = ConcurrentHashMap<String, Active>()
    private val cancelled = ConcurrentHashMap.newKeySet<String>()
    private val executor = Executors.newCachedThreadPool()

    fun isAvailable(): Boolean = connected

    @Synchronized
    fun pair(context: Context, port: Int, code: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false
        return try {
            val mgr = AdbManager.get(context)
            manager = mgr
            val host = AndroidUtils.getHostIpAddress(context)
            val ok = mgr.pair(host, port, code)
            if (ok) connect(context) else false
        } catch (e: Throwable) {
            false
        }
    }

    @Synchronized
    fun connect(context: Context): Boolean {
        return try {
            val mgr = AdbManager.get(context)
            manager = mgr
            connected = mgr.autoConnect(context, 5000)
            connected
        } catch (e: Throwable) {
            try {
                val mgr = AdbManager.get(context)
                manager = mgr
                connected = mgr.connect(5555)
            } catch (e2: Throwable) {
                connected = false
            }
            connected
        }
    }

    @Synchronized
    fun disconnect() {
        cancelActive()
        try {
            manager?.close()
        } catch (e: Throwable) {
            // Already disconnected.
        }
        connected = false
    }

    fun cancelActive() {
        active.keys.toList().forEach(::cancel)
        cancel("foreground")
    }

    fun cancel(executionId: String) {
        cancelled.add(executionId)
        active.remove(executionId)?.let { current ->
            current.future.cancel(true)
            runCatching { current.stream.close() }
        }
    }

    fun begin(executionId: String) {
        cancelled.remove(executionId)
    }

    fun exec(
        command: String,
        timeoutMs: Long,
        executionId: String = "foreground",
        onOutput: ((String, String) -> Unit)? = null
    ): RootShell.Result {
        if (!connected) return RootShell.Result(1, "", "ADB is not connected")
        if (active.containsKey(executionId)) return RootShell.Result(1, "", "Execution ID is already running")
        val mgr = manager ?: return RootShell.Result(1, "", "ADB is not connected")
        var stream: io.github.muntashirakon.adb.AdbStream? = null
        val marker = "__CONTROLLER_EXIT_${UUID.randomUUID().toString().replace("-", "")}__"
        val wrapped = "$command; __controller_status=\$?; printf '\\n${marker}%s\\n' \"\$__controller_status\""
        return try {
            stream = mgr.openStream("shell:$wrapped")
            val streamRef = stream
            val future = executor.submit<String> {
                val output = StringBuilder()
                streamRef.openInputStream().bufferedReader().useLines { lines ->
                    lines.forEach { line ->
                        val piece = "$line\n"
                        if (output.length < MAX_CAPTURE_CHARS) {
                            output.append(piece.take(MAX_CAPTURE_CHARS - output.length))
                        }
                        onOutput?.invoke(piece, "")
                    }
                }
                output.toString()
            }
            active[executionId] = Active(streamRef, future)
            if (executionId in cancelled) {
                cancel(executionId)
                return RootShell.Result(1, "", "ADB command cancelled")
            }
            val output = future.get(timeoutMs, TimeUnit.MILLISECONDS)
            val statusMatch = Regex("(?:^|\\n)${Regex.escape(marker)}(-?\\d+)\\s*$").find(output)
            val exitCode = statusMatch?.groupValues?.get(1)?.toIntOrNull() ?: 1
            val cleanOutput = if (statusMatch == null) output.trim()
                else output.substring(0, statusMatch.range.first).trim()
            RootShell.Result(exitCode, cleanOutput, if (statusMatch == null) "ADB exit status unavailable" else "")
        } catch (e: TimeoutException) {
            cancel(executionId)
            RootShell.Result(1, "", "ADB command timed out")
        } catch (e: Throwable) {
            active.remove(executionId)
            cancelled.remove(executionId)
            RootShell.Result(1, "", e.message ?: "ADB command failed")
        } finally {
            active.remove(executionId)
            cancelled.remove(executionId)
        }
    }

    fun execBytes(command: String, timeoutMs: Long, executionId: String = "foreground"): ByteArray {
        check(connected) { "ADB is not connected" }
        check(!active.containsKey(executionId)) { "Execution ID is already running" }
        val mgr = manager ?: throw IllegalStateException("ADB is not connected")
        var stream: io.github.muntashirakon.adb.AdbStream? = null
        try {
            stream = mgr.openStream("shell:$command")
            val streamRef = stream
            val future = executor.submit<ByteArray> {
                streamRef.openInputStream().readBytes()
            }
            active[executionId] = Active(streamRef, future)
            if (executionId in cancelled) {
                cancel(executionId)
                throw java.io.IOException("ADB command cancelled")
            }
            return future.get(timeoutMs, TimeUnit.MILLISECONDS)
        } catch (e: TimeoutException) {
            cancel(executionId)
            throw java.io.IOException("ADB command timed out")
        } finally {
            try {
                stream?.close()
            } catch (ignored: Exception) {
            }
            active.remove(executionId)
            cancelled.remove(executionId)
        }
    }

    private const val MAX_CAPTURE_CHARS = 24_000
}
