package dev.arrbrants.controller.agent.harness

import android.content.Context
import dev.arrbrants.controller.agent.RootShell
import dev.arrbrants.controller.agent.Shell
import java.io.File
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.Future
import java.util.concurrent.TimeUnit

data class TerminalSessionSnapshot(
    val id: String,
    val command: String,
    val cwd: String,
    val running: Boolean,
    val exitCode: Int?,
    val stdout: String,
    val stderr: String,
    val startedAt: Long
)

/** Process/session state is volatile and scoped to the selected shell backend. */
class TerminalSessionStore(
    private val context: Context,
    private val workspaceRoot: File = WorkspaceStore.root(context),
    private val maxSessions: Int = 12,
    private val commandRunner: (
        command: String,
        timeoutMs: Long,
        executionId: String,
        onOutput: (String, String) -> Unit
    ) -> RootShell.Result = { command, timeoutMs, executionId, onOutput ->
        Shell.exec(command, timeoutMs, executionId, onOutput)
    }
) {
    private data class Session(
        val id: String,
        val command: String,
        val cwd: String,
        val startedAt: Long,
        @Volatile var running: Boolean = true,
        @Volatile var exitCode: Int? = null,
        @Volatile var stdout: String = "",
        @Volatile var stderr: String = "",
        @Volatile var task: Future<*>? = null
    )

    private val sessions = ConcurrentHashMap<String, Session>()
    private val executor = Executors.newCachedThreadPool { task ->
        Thread(task, "controller-terminal").apply { isDaemon = true }
    }

    fun start(command: String, cwd: String, timeoutMs: Long): TerminalSessionSnapshot {
        require(command.isNotBlank()) { "Command is empty" }
        require(command.length <= 16_000) { "Command exceeds 16,000 characters" }
        if (sessions.size >= maxSessions) throw IllegalStateException("Terminal session limit reached")
        val directory = resolveCwd(cwd)
        val id = UUID.randomUUID().toString().substring(0, 12)
        Shell.begin(id)
        val wrapped = "cd ${RootShell.shellQuote(directory.absolutePath)} && $command"
        val workspaceBefore = WorkspaceStore.snapshot(context)
        val session = Session(id, command, directory.relativeTo(workspaceRoot.canonicalFile).path, System.currentTimeMillis())
        sessions[id] = session
        session.task = executor.submit {
            try {
                val result = commandRunner(
                    wrapped,
                    timeoutMs.coerceIn(1000, 10 * 60_000),
                    id
                ) { stdout, stderr ->
                    synchronized(session) {
                        session.stdout = (session.stdout + stdout).takeLast(MAX_OUTPUT)
                        session.stderr = (session.stderr + stderr).takeLast(MAX_OUTPUT)
                    }
                }
                session.stdout = result.stdout.take(MAX_OUTPUT)
                session.stderr = result.stderr.take(MAX_OUTPUT)
                session.exitCode = result.code
                try {
                    WorkspaceStore.syncChanged(context, workspaceBefore)
                } catch (e: Exception) {
                    session.stderr = (session.stderr + "\nWorkspace sync failed: ${e.message}").take(MAX_OUTPUT)
                }
            } catch (e: Exception) {
                session.stderr = (e.message ?: "Command failed").take(MAX_OUTPUT)
                session.exitCode = -1
            } finally {
                session.running = false
            }
        }
        return snapshot(session)
    }

    fun get(id: String): TerminalSessionSnapshot? = sessions[id]?.let(::snapshot)

    fun output(id: String, maxChars: Int = MAX_OUTPUT): TerminalSessionSnapshot? =
        sessions[id]?.let { session -> snapshot(session, maxChars.coerceIn(1, MAX_OUTPUT)) }

    fun terminate(id: String): Boolean {
        val session = sessions[id] ?: return false
        if (!session.running) return false
        Shell.cancel(id)
        session.task?.cancel(true)
        session.stderr = (session.stderr + "\n[terminated by user]").take(MAX_OUTPUT)
        session.exitCode = 130
        session.running = false
        return true
    }

    fun cancelAll() {
        sessions.values.filter { it.running }.forEach { terminate(it.id) }
    }

    fun list(): List<TerminalSessionSnapshot> = sessions.values
        .sortedByDescending { it.startedAt }
        .map(::snapshot)

    private fun resolveCwd(cwd: String): File {
        val root = workspaceRoot.canonicalFile
        val candidate = File(root, cwd.ifBlank { "." }).canonicalFile
        if (candidate.path != root.path && !candidate.path.startsWith(root.path + File.separator)) {
            throw SecurityException("Working directory must stay inside the selected workspace")
        }
        if (!candidate.isDirectory) throw IllegalArgumentException("Working directory does not exist")
        return candidate
    }

    private fun snapshot(session: Session, maxChars: Int = MAX_OUTPUT) = TerminalSessionSnapshot(
        session.id, session.command, session.cwd, session.running, session.exitCode,
        session.stdout.takeLast(maxChars), session.stderr.takeLast(maxChars), session.startedAt
    )

    companion object {
        private const val MAX_OUTPUT = 24_000
    }
}
