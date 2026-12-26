package dev.arrbrants.controller.agent.harness

import dev.arrbrants.controller.llm.LlmClient
import org.json.JSONObject
import java.util.concurrent.ConcurrentHashMap

class AgentToolRegistry(
    tools: List<AgentTool>,
    private val confirm: (AgentTool, JSONObject) -> Boolean = { _, _ -> true }
) {
    private val byName = ConcurrentHashMap<String, AgentTool>()

    init {
        for (tool in tools) {
            require(TOOL_NAME.matches(tool.name)) { "Invalid tool name '${tool.name}'" }
            require(byName.putIfAbsent(tool.name, tool) == null) {
                "Duplicate tool '${tool.name}'"
            }
        }
    }

    fun definitions(): List<LlmClient.ToolDefinition> = byName.values
        .sortedBy { it.name }
        .map { LlmClient.ToolDefinition(it.name, it.description, it.parameters()) }

    fun find(name: String): AgentTool? = byName[name]

    fun execute(call: LlmClient.ToolCall): ToolResult {
        val tool = byName[call.name] ?: return ToolResult.failure("Unsupported tool '${call.name}'")
        val args = try {
            JSONObject(call.arguments)
        } catch (e: Exception) {
            return ToolResult.failure("Malformed arguments: ${e.message ?: "expected a JSON object"}")
        }
        return try {
            val needsConfirmation = tool.needsConfirmation(args)
            if (needsConfirmation && !confirm(tool, args)) {
                ToolResult.failure("User declined confirmation")
            } else {
                tool.execute(args)
            }
        } catch (e: Exception) {
            ToolResult.failure(e.message ?: e.javaClass.simpleName)
        }
    }

    companion object {
        private val TOOL_NAME = Regex("^[a-z][a-z0-9_]{0,63}$")
    }
}
