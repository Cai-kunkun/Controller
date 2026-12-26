package dev.arrbrants.controller.agent

import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

/**
 * Runs commands through the device's `su` binary (KernelSU, Magisk, …).
 * Each call is a fresh `su -c` process: simple and fast enough for
 * screencap / input actions.
 */
object RootShell {

    private val activeProcesses = ConcurrentHashMap<String, Process>()
    private val cancelledExecutions = ConcurrentHashMap.newKeySet<String>()

    /** Let Android resolve the root manager's supported `su` entry point via PATH. */
    private val SU_CANDIDATES = listOf("su")

    data class Result(val code: Int, val stdout: String, val stderr: String) {
        val ok: Boolean get() = code == 0
    }

    fun isRootAvailable(): Boolean = try {
        // Root is granted manually in the KernelSU/Magisk manager; a denied
        // `su` exits immediately, so a short timeout is enough.
        exec("id", 10000).stdout.contains("uid=0")
    } catch (e: Exception) {
        false
    }

    fun exec(
        command: String,
        timeoutMs: Long = 20000,
        executionId: String = "foreground",
        onOutput: ((stdout: String, stderr: String) -> Unit)? = null
    ): Result {
        val process = startSu(command)
        return runProcess(process, timeoutMs, executionId, onOutput)
    }

    /** Runs a command and returns its raw stdout (used for binary output such as `screencap -p`). */
    fun execBytes(command: String, timeoutMs: Long = 20000, executionId: String = "foreground"): ByteArray {
        val process = startSu(command)
        return readProcessBytes(process, timeoutMs, command, executionId)
    }

    /** Interrupts the currently running root or Shizuku process, if any. */
    fun cancelActive() {
        activeProcesses.keys.toList().forEach(::cancel)
        cancel("foreground")
    }

    fun cancel(executionId: String) {
        cancelledExecutions.add(executionId)
        activeProcesses.remove(executionId)?.destroyForcibly()
    }

    fun begin(executionId: String) {
        cancelledExecutions.remove(executionId)
    }

    /** Shared by the root, Shizuku and ADB backends. */
    internal fun readProcessBytes(
        process: Process,
        timeoutMs: Long,
        command: String,
        executionId: String = "foreground"
    ): ByteArray {
        if (executionId in cancelledExecutions) {
            process.destroyForcibly()
            throw IOException("Command cancelled")
        }
        activeProcesses[executionId] = process
        if (executionId in cancelledExecutions) {
            activeProcesses.remove(executionId, process)
            process.destroyForcibly()
            throw IOException("Command cancelled")
        }
        val err = StringBuilder()
        try {
            val pumpErr = Thread {
                try {
                    process.errorStream.bufferedReader().forEachLine { err.appendLine(it) }
                } catch (e: Exception) {
                    // Stream closed; nothing to do.
                }
            }
            pumpErr.start()
            val bytes = process.inputStream.readBytes()
            if (!process.waitFor(timeoutMs, TimeUnit.MILLISECONDS)) {
                process.destroyForcibly()
                throw IOException("Command timed out: $command")
            }
            pumpErr.join(500)
            if (bytes.isEmpty() && process.exitValue() != 0) {
                throw IOException(err.toString().trim().ifBlank { "Command failed (${process.exitValue()})" })
            }
            return bytes
        } finally {
            activeProcesses.remove(executionId, process)
            cancelledExecutions.remove(executionId)
        }
    }

    /** Shared by the root and Shizuku backends. */
    internal fun runProcess(
        process: Process,
        timeoutMs: Long,
        executionId: String = "foreground",
        onOutput: ((stdout: String, stderr: String) -> Unit)? = null
    ): Result {
        if (executionId in cancelledExecutions) {
            process.destroyForcibly()
            throw IOException("Command cancelled")
        }
        activeProcesses[executionId] = process
        if (executionId in cancelledExecutions) {
            activeProcesses.remove(executionId, process)
            process.destroyForcibly()
            throw IOException("Command cancelled")
        }
        val out = StringBuilder()
        val err = StringBuilder()
        try {
            val pumpOut = Thread {
                try {
                    process.inputStream.bufferedReader().forEachLine {
                        synchronized(out) {
                            if (out.length < MAX_CAPTURE_CHARS) out.appendLine(it.take(MAX_CAPTURE_CHARS - out.length))
                        }
                        onOutput?.invoke("$it\n", "")
                    }
                } catch (e: Exception) {
                    // Stream closed (e.g. after a timeout kill); nothing to do.
                }
            }
            val pumpErr = Thread {
                try {
                    process.errorStream.bufferedReader().forEachLine {
                        synchronized(err) {
                            if (err.length < MAX_CAPTURE_CHARS) err.appendLine(it.take(MAX_CAPTURE_CHARS - err.length))
                        }
                        onOutput?.invoke("", "$it\n")
                    }
                } catch (e: Exception) {
                    // Same as above.
                }
            }
            pumpOut.start()
            pumpErr.start()
            if (!process.waitFor(timeoutMs, TimeUnit.MILLISECONDS)) {
                process.destroyForcibly()
                throw IOException("Command timed out")
            }
            pumpOut.join(500)
            pumpErr.join(500)
            return Result(
                process.exitValue(),
                synchronized(out) { out.toString().trim() },
                synchronized(err) { err.toString().trim() }
            )
        } finally {
            activeProcesses.remove(executionId, process)
            cancelledExecutions.remove(executionId)
        }
    }

    private fun startSu(command: String): Process {
        val failures = ArrayList<String>()
        for (candidate in SU_CANDIDATES) {
            try {
                return ProcessBuilder(candidate, "-c", command).start()
            } catch (e: IOException) {
                failures += "$candidate: ${e.message ?: e.javaClass.simpleName}"
            }
        }
        throw IOException(
            "Cannot start su. Tried ${failures.joinToString("; ")}. " +
                "The Android process cannot execute the available su binary. Check the root manager's " +
                "app authorization and executable policy; this is separate from shell command permissions."
        )
    }

    /** Single-quotes a string so it survives `sh -c` parsing. */
    fun shellQuote(s: String): String = "'" + s.replace("'", "'\\''") + "'"

    private const val MAX_CAPTURE_CHARS = 24_000
}
