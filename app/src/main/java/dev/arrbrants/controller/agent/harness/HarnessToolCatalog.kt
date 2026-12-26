package dev.arrbrants.controller.agent.harness

import android.content.Context
import android.os.Handler
import android.os.Looper
import dev.arrbrants.controller.agent.ActionExecutor
import dev.arrbrants.controller.data.PluginStore
import dev.arrbrants.controller.llm.LlmClient

object HarnessToolCatalog {
    fun definitions(context: Context): List<LlmClient.ToolDefinition> {
        val sessions = TerminalSessionStore(context)
        val tools = ArrayList<AgentTool>()
        tools += WorkspaceTools(context).all()
        tools += TerminalTools(sessions).all()
        tools += TaskNotesTool(TaskNotesStore(context, -1))
        val schemaExecutor = ActionExecutor(context, Handler(Looper.getMainLooper()), { false }) { _, _ -> }
        tools += DeviceActionTool(context, schemaExecutor) { false }
        val definitions = tools.map { LlmClient.ToolDefinition(it.name, it.description, it.parameters()) }
            .toMutableList()
        for (plugin in PluginStore.enabled(context)) {
            val function = plugin.toolJson().getJSONObject("function")
            definitions += LlmClient.ToolDefinition(
                function.getString("name"),
                function.optString("description", plugin.name),
                function.getJSONObject("parameters")
            )
        }
        return definitions
    }
}
