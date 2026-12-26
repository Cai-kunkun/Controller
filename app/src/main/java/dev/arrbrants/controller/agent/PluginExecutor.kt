package dev.arrbrants.controller.agent

import android.content.Context
import dev.arrbrants.controller.data.Plugin
import dev.arrbrants.controller.data.PluginStep
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/**
 * Runs one declarative plugin on the agent worker thread: shell, HTTP and
 * built-in UI actions. Results are capped before they go back to the model.
 */
class PluginExecutor(
    private val context: Context,
    private val actions: ActionExecutor?,
    private val isStopRequested: () -> Boolean = { false },
    private val requestConfirmation: (AgentProtocol.Action) -> Boolean = { true },
    private val onProgress: (String) -> Unit = {}
) {

    @Volatile private var activeConnection: HttpURLConnection? = null

    fun cancel() {
        activeConnection?.disconnect()
        activeConnection = null
    }

    fun run(plugin: Plugin, args: JSONObject): String {
        val output = StringBuilder()
        var last = ""
        for ((index, step) in plugin.steps.withIndex()) {
            if (isStopRequested()) return "stopped"
            onProgress("${plugin.name}: ${index + 1}/${plugin.steps.size} ${step.type}")
            val result = try {
                when (step.type) {
                    "shell" -> shell(fill(step.shell.orEmpty(), args, last))
                    "http" -> http(step, args, last)
                    "action" -> action(step, args, last)
                    else -> "$ERROR unsupported step"
                }
            } catch (e: Exception) {
                "$ERROR ${e.message ?: "step failed"}"
            }
            if (result.startsWith(ERROR)) {
                return "step ${index + 1} failed: ${result.removePrefix(ERROR)}".take(2000)
            }
            last = result
            output.append(result.take(2000)).append('\n')
        }
        return output.toString().trim().take(6000).ifBlank { "ok" }
    }

    private fun shell(command: String): String {
        // Plugin shell steps run as root with model-supplied arguments, so a
        // prompt injection in on-screen content could otherwise talk the
        // model into destructive commands. Block the irreversible ones and
        // let the model report back instead of executing them.
        DESTRUCTIVE.firstOrNull { it.containsMatchIn(command) }?.let {
            return "$ERROR blocked destructive command (matched ${it.pattern}); " +
                "ask the user to run it manually if it is really intended"
        }
        val result = Shell.exec(command, 20_000)
        val out = result.stdout.trim()
        val err = result.stderr.trim()
        if (!result.ok) {
            return "$ERROR ${err.ifBlank { out }.ifBlank { "exit ${result.code}" }}"
        }
        return out.ifBlank { err }.take(4000)
    }

    private fun http(step: PluginStep, args: JSONObject, last: String): String {
        if (isStopRequested()) return "$ERROR stopped"
        val url = fill(step.url.orEmpty(), args, last)
        val conn = URL(url).openConnection() as HttpURLConnection
        activeConnection = conn
        return try {
            conn.requestMethod = step.method ?: "GET"
            conn.connectTimeout = 10_000
            conn.readTimeout = 15_000
            for ((key, value) in step.headers) {
                conn.setRequestProperty(key, fill(value, args, last))
            }
            if (conn.requestMethod == "POST") {
                conn.doOutput = true
                conn.setRequestProperty("Content-Type", "application/json")
                for ((key, value) in step.headers) {
                    conn.setRequestProperty(key, fill(value, args, last))
                }
                conn.outputStream.use {
                    it.write(fill(step.body.orEmpty(), args, last).toByteArray())
                }
            }
            val code = conn.responseCode
            if (isStopRequested()) return "$ERROR stopped"
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val body = stream?.bufferedReader()?.use { it.readText() }.orEmpty()
            if (code in 200..299) body.take(4000)
            else "$ERROR HTTP $code ${body.take(500)}"
        } finally {
            conn.disconnect()
            if (activeConnection === conn) activeConnection = null
        }
    }

    private fun action(step: PluginStep, args: JSONObject, last: String): String {
        val executor = actions ?: return "$ERROR UI actions unavailable"
        val action = when (step.action) {
            "tap" -> AgentProtocol.Action.Tap(step.x ?: 0, step.y ?: 0)
            "tap_text" -> AgentProtocol.Action.TapText(fill(step.text.orEmpty(), args, last))
            "text" -> AgentProtocol.Action.Text(fill(step.text.orEmpty(), args, last))
            "wait" -> AgentProtocol.Action.Wait(step.ms ?: 1000)
            "key" -> AgentProtocol.Action.Key(fill(step.text.orEmpty(), args, last))
            else -> return "$ERROR unknown action"
        }
        if (AgentProtocol.requiresConfirmation(action) && !requestConfirmation(action)) {
            return "$ERROR user declined confirmation"
        }
        val error = executor.execute(action)
        return error?.let { "$ERROR $it" } ?: "ok"
    }

    private fun fill(template: String, args: JSONObject, last: String): String {
        var out = template.replace("{{result}}", last)
        for (key in args.keys()) {
            out = out.replace("{{$key}}", args.optString(key))
        }
        return out
    }

    private companion object {
        const val ERROR = "ERROR:"

        /** Irreversible or device-altering commands a plugin must never run unattended. */
        val DESTRUCTIVE = listOf(
            Regex("""\brm\s+(-[a-zA-Z]*[rf][a-zA-Z]*\s+)+/"""),
            Regex("""\bdd\b.*\bof=/dev/"""),
            Regex("""\bmkfs\b"""),
            Regex("""\bpm\s+uninstall\b"""),
            Regex("""\bpm\s+clear\b"""),
            Regex("""\b(reboot|poweroff|halt|shutdown)\b"""),
            Regex("""\bsetenforce\s+0\b"""),
            Regex("""\bchmod\s+(-R\s+)?777\s+/"""),
            Regex(""">\s*/dev/block/"""),
            Regex("""\bwipe\b|\bfactory_?reset\b""", RegexOption.IGNORE_CASE)
        )
    }
}
