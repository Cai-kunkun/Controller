package dev.arrbrants.controller.agent.harness

import android.content.Context
import dev.arrbrants.controller.R
import dev.arrbrants.controller.agent.ActionExecutor
import dev.arrbrants.controller.agent.AgentProtocol
import dev.arrbrants.controller.agent.PluginExecutor
import dev.arrbrants.controller.agent.Shell
import dev.arrbrants.controller.data.AppPrefs
import dev.arrbrants.controller.data.ChatMessage
import dev.arrbrants.controller.data.ConversationStore
import dev.arrbrants.controller.data.PluginStore
import dev.arrbrants.controller.data.StatsStore
import dev.arrbrants.controller.llm.LlmClient
import dev.arrbrants.controller.llm.MessageMapper
import org.json.JSONObject
import java.io.IOException

/** Model/tool orchestration separated from foreground-service lifecycle and Android notifications. */
class AgentRuntime(
    private val context: Context,
    private val conversationId: Long,
    private val isCancelled: () -> Boolean,
    private val confirm: (AgentTool, JSONObject) -> Boolean,
    private val onEvent: (String) -> Unit = {}
) {
    private val app = context.applicationContext
    private val prefs = AppPrefs.get(app)
    private val taskNotes = TaskNotesStore(app, conversationId)
    private val sessions = TerminalSessionStore(app)
    private val actionExecutor = ActionExecutor(
        app,
        android.os.Handler(android.os.Looper.getMainLooper()),
        isCancelled
    ) { _, text -> onEvent(text) }
    private val pluginExecutor = PluginExecutor(
        app,
        actionExecutor,
        isStopRequested = isCancelled,
        requestConfirmation = { action ->
            confirm(
                object : AgentTool {
                    override val name = "plugin_ui_action"
                    override val description = AgentProtocol.describe(action)
                    override val permission = ToolPermission.DEVICE
                    override val confirmation = ConfirmationPolicy.ALWAYS
                    override fun parameters() = objectSchema(JSONObject())
                    override fun execute(arguments: JSONObject) = ToolResult(true, "confirmed")
                },
                JSONObject().put("action", AgentProtocol.describe(action))
            )
        },
        onProgress = onEvent
    )

    private val history = ArrayList<LlmClient.Msg>()
    private val stepLog = ArrayList<String>()
    private var notes: String? = null
    private var originalTask = ""
    private var calls = 0
    private var compactions = 0
    private var lastPromptTokens = 0L
    private var completed = false

    fun cancel() {
        sessions.cancelAll()
        pluginExecutor.cancel()
        Shell.cancelActive()
    }

    fun run(initialCalls: List<LlmClient.ToolCall> = emptyList()): String {
        val cfg = AppPrefs.config(app)
        val maxCalls = AppPrefs.agentMaxToolCalls(app)
        if (cfg.baseUrl.isBlank() || cfg.model.isBlank()) {
            return fail("Configure a provider and model first")
        }
        return try {
            emit("Preparing workspace at ${WorkspaceStore.root(app).absolutePath} · ${Shell.currentMode()}")
            history += LlmClient.Msg("system", HarnessPrompt.system(AppPrefs.persona(app)))
            val storedMessages = ConversationStore.loadAll(prefs).find { it.id == conversationId }?.messages.orEmpty()
            originalTask = storedMessages.lastOrNull { it.role == "user" }?.content.orEmpty()
            notes = taskNotes.get().ifBlank { null }
            val promptHistory = storedMessages.filterNot {
                it.role == "assistant" && it.content == app.getString(R.string.agent_auto_start)
            }
            history += MessageMapper.history(
                app,
                promptHistory,
                MessageMapper.AGENT_BUDGET_TOKENS
            )
            var callsToRun = initialCalls
            if (callsToRun.isNotEmpty()) {
                if (callsToRun.all { it.id.startsWith("dsml_") }) {
                    history += LlmClient.Msg("assistant", AgentProtocol.toDsml(callsToRun))
                } else {
                    history += LlmClient.Msg("assistant", "", toolCalls = callsToRun)
                }
            }
            while (!isCancelled() && calls < maxCalls && !completed) {
                calls++
                if (callsToRun.isEmpty()) {
                    val ask = LlmClient.Msg(
                        "user",
                        "Continue the user's task. Inspect and act using available tools. " +
                        "Finish with a concise plain-text summary when complete." +
                            if (notes.isNullOrBlank()) "" else "\nPersistent task notes:\n$notes"
                    )
                    compactIfNeeded(cfg)
                    history += ask
                    val reply = LlmClient.send(
                        cfg.copy(toolDefinitions = definitions(), plugins = emptyList()),
                        history
                    )
                    lastPromptTokens = reply.usage.promptTokens
                    StatsStore.record(prefs, conversationId, reply.usage)
                    if (reply.toolCalls.isNotEmpty()) {
                        history += LlmClient.Msg("assistant", reply.text, toolCalls = reply.toolCalls)
                        callsToRun = reply.toolCalls
                    } else if (reply.text.isNotBlank()) {
                        history += LlmClient.Msg("assistant", reply.text)
                        if (AgentProtocol.containsToolMarkup(reply.text)) {
                            callsToRun = AgentProtocol.dsmlToolCalls(reply.text)
                        } else {
                            append(ChatMessage("assistant", reply.text, reasoning = reply.reasoning.ifBlank { null }))
                            return reply.text
                        }
                    }
                    if (callsToRun.isEmpty()) {
                        history += LlmClient.Msg(
                            "user",
                            "Please continue with an available tool call, or provide a final plain-text result."
                        )
                        continue
                    }
                }

                val results = ArrayList<LlmClient.Msg>()
                val images = ArrayList<LlmClient.Msg>()
                val toolRegistry = registry(cfg)
                var cancelledInBatch = false
                for (call in callsToRun) {
                    if (isCancelled()) {
                        cancelledInBatch = true
                        break
                    }
                    val tool = toolRegistry.find(call.name)
                    append(
                        ChatMessage(
                            role = "assistant",
                            content = "",
                            eventType = "tool_call",
                            eventTitle = call.name,
                            eventStatus = "Running"
                        )
                    )
                    onEvent("Tool · ${call.name}")
                    val result = toolRegistry.execute(call)
                    val summary = result.output.ifBlank { result.error.orEmpty() }
                    val resultEvent = "${call.name} · ${if (result.ok) "completed" else result.error.orEmpty()}\n${summary.take(1400)}"
                    onEvent(resultEvent)
                    append(
                        ChatMessage(
                            role = "assistant",
                            content = summary.take(ToolResult.MAX_OUTPUT_CHARS),
                            imagePath = result.imagePath,
                            eventType = "tool_event",
                            eventTitle = call.name,
                            eventStatus = if (result.ok) "Completed" else "Failed"
                        )
                    )
                    if (tool?.name == "device_action") {
                        parseDeviceCompletion(call)?.let {
                            if (it.action is AgentProtocol.Action.Done) completed = true
                            if (!it.notes.isNullOrBlank()) {
                                notes = it.notes
                                taskNotes.set(it.notes)
                            }
                        }
                    }
                    if (call.name == "set_task_notes") {
                        notes = runCatching { JSONObject(call.arguments).optString("notes") }.getOrNull()
                    }
                    if (result.completedTask) completed = true
                    stepLog += "${call.name}: ${summary.take(500)}"
                    if (stepLog.size > MAX_HISTORY_EVENTS) stepLog.removeAt(0)
                    val payload = if (result.ok) result.toJson() else ToolResult(false, result.output, result.error).toJson()
                    if (!call.id.startsWith("dsml_")) {
                        results += LlmClient.Msg("tool", payload, toolCallId = call.id)
                        if (result.imageDataUrls.isNotEmpty()) {
                            images += LlmClient.Msg(
                                "user", "Current device screen after ${call.name}.",
                                result.imageDataUrls, result.imageDataUrls.size * SCREENSHOT_TOKEN_ESTIMATE
                            )
                        }
                    } else {
                        results += LlmClient.Msg(
                            "user",
                            "<｜DSML｜tool_result name=\"${call.name}\">$payload</｜DSML｜tool_result>"
                        )
                        if (result.imageDataUrls.isNotEmpty()) {
                            images += LlmClient.Msg(
                                "user", "Current device screen after ${call.name}.",
                                result.imageDataUrls, result.imageDataUrls.size * SCREENSHOT_TOKEN_ESTIMATE
                            )
                        }
                    }
                }
                if (cancelledInBatch) {
                    for (call in callsToRun.drop(results.size)) {
                        if (!call.id.startsWith("dsml_")) {
                            results += LlmClient.Msg(
                                "tool",
                                ToolResult.failure("Task cancelled before tool execution").toJson(),
                                toolCallId = call.id
                            )
                        }
                    }
                }
                history += results
                history += images
                callsToRun = emptyList()
            }
            val reason = when {
                isCancelled() -> "Task cancelled"
                completed -> "Task completed."
                else -> "Reached the $maxCalls tool-call safety limit"
            }
            append(ChatMessage("assistant", reason))
            reason
        } catch (e: Exception) {
            val error = if (isCancelled()) "Task cancelled" else e.message ?: e.javaClass.simpleName
            append(ChatMessage("assistant", "Agent error: $error"))
            error
        }
    }

    private fun registry(cfg: LlmClient.Config): AgentToolRegistry = AgentToolRegistry(
        buildList {
            addAll(WorkspaceTools(app).all())
            addAll(TerminalTools(sessions).all())
            add(TaskNotesTool(taskNotes))
            add(DeviceActionTool(app, actionExecutor, isCancelled))
            addAll(PluginStore.enabled(app).map { PluginAgentTool(it, pluginExecutor) })
        },
        confirm = confirm
    )

    private fun definitions(): List<LlmClient.ToolDefinition> = registry(AppPrefs.config(app))
        .definitions()

    private fun parseDeviceCompletion(call: LlmClient.ToolCall): AgentProtocol.Step? = try {
        AgentProtocol.stepFromArguments(JSONObject(call.arguments))
    } catch (_: Exception) { null }

    private fun compactIfNeeded(cfg: LlmClient.Config) {
        val projected = history.sumOf { it.approxTokens.toLong() }
        if (projected < (AppPrefs.contextWindow(app) * COMPACT_AT).toLong()) return
        val keep = history.takeLast(KEEP_MESSAGES).filter { message ->
            message.role != "tool" && message.toolCalls.isEmpty() &&
                !message.text.contains("tool_result") &&
                !message.text.contains("<｜DSML｜invoke")
        }
        history.clear()
        history += LlmClient.Msg(
            "system",
            "You are Controller, a local Android Agent Harness. Use tools to work within the selected " +
                "workspace and selected shell backend. Keep all paths inside the workspace. " +
                "Use DSML tool calls when native tool calling is unavailable.\n" +
                "Original user task: $originalTask\n" +
                "Task progress:\n" + stepLog.takeLast(40).joinToString("\n") +
                "\nPersistent notes: ${notes.orEmpty()}"
        )
        history += keep
        compactions++
        StatsStore.bumpCompaction(prefs, conversationId)
        emit("Context compacted (${cfg.model}); retained recent tool history")
    }

    private fun fail(message: String): String {
        append(ChatMessage("assistant", message))
        return message
    }

    private fun append(message: ChatMessage) {
        ConversationStore.append(prefs, conversationId, message, context.getString(R.string.agent_chat_title))
    }

    private fun emit(message: String) {
        onEvent(message)
        val title = message.substringBefore(" · ").take(80)
        val body = message.substringAfter(" · ", "").takeIf { it != message }.orEmpty()
        val status = when {
            message.startsWith("Preparing") -> "Preparing"
            message.startsWith("Context compacted") -> "Context"
            else -> "Info"
        }
        append(
            ChatMessage(
                role = "assistant",
                content = body.ifBlank { message },
                eventType = "agent_status",
                eventTitle = title,
                eventStatus = status
            )
        )
    }

    companion object {
        private const val MAX_HISTORY_EVENTS = 120
        private const val KEEP_MESSAGES = 18
        private const val COMPACT_AT = 0.88
        private const val SCREENSHOT_TOKEN_ESTIMATE = 1800
    }
}
