package dev.arrbrants.controller.util

import java.util.concurrent.Executors

/** Shared daemon-backed executor for short application I/O work. */
object AppExecutors {
    private val ioExecutor = Executors.newCachedThreadPool { runnable ->
        Thread(runnable, "controller-io").apply { isDaemon = true }
    }

    fun io(block: () -> Unit) {
        ioExecutor.execute(block)
    }
}
