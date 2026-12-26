package dev.arrbrants.controller.agent

import android.content.Context
import dev.arrbrants.controller.data.AppPrefs

/** Chooses the shell backend: root (su), Shizuku or ADB wireless debugging. */
object Shell {

    @Volatile private var appContext: Context? = null
    @Volatile private var mode: String = "root"

    fun init(context: Context) {
        appContext = context.applicationContext
        refresh()
    }

    fun refresh() {
        val ctx = appContext ?: return
        mode = AppPrefs.shellMode(ctx)
    }

    fun currentMode(): String = mode

    fun isAvailable(): Boolean = when (mode) {
        "shizuku" -> ShizukuBackend.isAvailable()
        "adb" -> AdbBackend.isAvailable()
        else -> RootShell.isRootAvailable()
    }

    fun exec(
        command: String,
        timeoutMs: Long = 20000,
        executionId: String = "foreground",
        onOutput: ((stdout: String, stderr: String) -> Unit)? = null
    ): RootShell.Result = when (mode) {
        "shizuku" -> ShizukuBackend.exec(command, timeoutMs, executionId, onOutput)
        "adb" -> AdbBackend.exec(command, timeoutMs, executionId, onOutput)
        else -> RootShell.exec(command, timeoutMs, executionId, onOutput)
    }

    /** Raw stdout, for binary commands such as `screencap -p`. */
    fun execBytes(command: String, timeoutMs: Long = 20000): ByteArray = when (mode) {
        "shizuku" -> ShizukuBackend.execBytes(command, timeoutMs)
        "adb" -> AdbBackend.execBytes(command, timeoutMs)
        else -> RootShell.execBytes(command, timeoutMs)
    }

    fun cancelActive() = when (mode) {
        "adb" -> AdbBackend.cancelActive()
        else -> RootShell.cancelActive()
    }

    fun cancel(executionId: String) = when (mode) {
        "adb" -> AdbBackend.cancel(executionId)
        else -> RootShell.cancel(executionId)
    }

    fun begin(executionId: String) = when (mode) {
        "adb" -> AdbBackend.begin(executionId)
        else -> RootShell.begin(executionId)
    }
}
