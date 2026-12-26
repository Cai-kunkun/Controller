package dev.arrbrants.controller.agent.harness

import org.json.JSONObject

class TerminalTools(private val sessions: TerminalSessionStore) {
    fun all(): List<AgentTool> = listOf(RunCommand(), StartProcess(), GetStatus(), GetOutput(), Terminate())

    private inner class RunCommand : AgentTool {
        override val name = "run_command"
        override val description = "Run a command in the selected workspace with the currently selected Root/Shizuku/ADB backend; returns bounded stdout, stderr, exit code, and session ID."
        override val permission = ToolPermission.TERMINAL
        override val confirmation = ConfirmationPolicy.ALWAYS
        override fun parameters() = objectSchema(
            JSONObject().put("command", stringSchema("Shell command"))
                .put("cwd", stringSchema("Workspace-relative working directory, default ."))
                .put("timeout_ms", intSchema("Timeout, 1000..600000")), listOf("command")
        )
        override fun execute(arguments: JSONObject): ToolResult {
            val session = sessions.start(
                arguments.optString("command"), arguments.optString("cwd", "."),
                arguments.optLong("timeout_ms", 120_000).coerceIn(1000, 600_000)
            )
            try {
                while (sessions.get(session.id)?.running == true) Thread.sleep(40)
            } catch (e: InterruptedException) {
                sessions.terminate(session.id)
                Thread.currentThread().interrupt()
                return ToolResult.failure("Command wait cancelled; session ${session.id} was terminated")
            }
            val finished = sessions.get(session.id) ?: return ToolResult.failure("Process session disappeared")
            return ToolResult(
                finished.exitCode == 0,
                "session=${finished.id} cwd=${finished.cwd} exit=${finished.exitCode}\nstdout:\n${finished.stdout}\nstderr:\n${finished.stderr}",
                if (finished.exitCode == 0) null else "Command exited ${finished.exitCode}"
            )
        }
    }

    private inner class StartProcess : AgentTool {
        override val name = "start_process"
        override val description = "Start a command in the selected workspace and return immediately with a session ID."
        override val permission = ToolPermission.TERMINAL
        override val confirmation = ConfirmationPolicy.ALWAYS
        override fun parameters() = objectSchema(
            JSONObject().put("command", stringSchema("Shell command"))
                .put("cwd", stringSchema("Workspace-relative working directory, default ."))
                .put("timeout_ms", intSchema("Maximum lifetime, default 600000")), listOf("command")
        )
        override fun execute(arguments: JSONObject): ToolResult {
            val session = sessions.start(
                arguments.optString("command"), arguments.optString("cwd", "."),
                arguments.optLong("timeout_ms", 600_000).coerceIn(1000, 600_000)
            )
            return ToolResult(true, "Started session ${session.id} (backend-selected command runner), cwd=${session.cwd}")
        }
    }

    private inner class GetStatus : AgentTool {
        override val name = "get_process_status"
        override val description = "Inspect whether a terminal session is running and get its exit code."
        override val permission = ToolPermission.TERMINAL
        override fun parameters() = objectSchema(JSONObject().put("session_id", stringSchema("Terminal session ID")), listOf("session_id"))
        override fun execute(arguments: JSONObject): ToolResult = sessions.get(arguments.optString("session_id"))
            ?.let { ToolResult(true, "session=${it.id} running=${it.running} exit=${it.exitCode} cwd=${it.cwd}") }
            ?: ToolResult.failure("Unknown terminal session")
    }

    private inner class GetOutput : AgentTool {
        override val name = "get_process_output"
        override val description = "Read the latest bounded stdout/stderr and state from a terminal session."
        override val permission = ToolPermission.TERMINAL
        override fun parameters() = objectSchema(
            JSONObject().put("session_id", stringSchema("Terminal session ID"))
                .put("max_chars", intSchema("Maximum output characters, 1..24000")), listOf("session_id")
        )
        override fun execute(arguments: JSONObject): ToolResult {
            val session = sessions.output(arguments.optString("session_id"), arguments.optInt("max_chars", 12_000))
                ?: return ToolResult.failure("Unknown terminal session")
            return ToolResult(true, "session=${session.id} running=${session.running} exit=${session.exitCode}\nstdout:\n${session.stdout}\nstderr:\n${session.stderr}")
        }
    }

    private inner class Terminate : AgentTool {
        override val name = "terminate_process"
        override val description = "Stop a running terminal session."
        override val permission = ToolPermission.TERMINAL
        override val confirmation = ConfirmationPolicy.ALWAYS
        override fun parameters() = objectSchema(JSONObject().put("session_id", stringSchema("Terminal session ID")), listOf("session_id"))
        override fun execute(arguments: JSONObject): ToolResult = if (sessions.terminate(arguments.optString("session_id"))) {
            ToolResult(true, "Terminated ${arguments.optString("session_id")}")
        } else ToolResult.failure("Unknown or already-finished terminal session")
    }
}
