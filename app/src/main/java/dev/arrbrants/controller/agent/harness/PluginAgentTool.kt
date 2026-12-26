package dev.arrbrants.controller.agent.harness

import dev.arrbrants.controller.agent.PluginExecutor
import dev.arrbrants.controller.data.Plugin
import org.json.JSONObject

class PluginAgentTool(
    private val plugin: Plugin,
    private val executor: PluginExecutor
) : AgentTool {
    override val name: String get() = plugin.toolName
    override val description: String get() = plugin.description.ifBlank { plugin.name }
    override val permission = ToolPermission.PLUGIN
    override val confirmation = if (plugin.steps.any { it.type == "shell" || it.type == "http" }) {
        ConfirmationPolicy.ALWAYS
    } else ConfirmationPolicy.NEVER

    override fun parameters(): JSONObject = runCatching { JSONObject(plugin.parameters) }
        .getOrElse { objectSchema(JSONObject()) }

    override fun execute(arguments: JSONObject): ToolResult {
        val output = executor.run(plugin, arguments)
        val failed = output.startsWith("step ") && output.contains(" failed:")
        return ToolResult(!failed, output, if (failed) output else null)
    }
}
