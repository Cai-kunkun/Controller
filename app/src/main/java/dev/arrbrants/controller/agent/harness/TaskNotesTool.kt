package dev.arrbrants.controller.agent.harness

import android.content.Context
import dev.arrbrants.controller.data.AppPrefs
import org.json.JSONObject

class TaskNotesStore(private val context: Context, private val conversationId: Long) {
    private val key = "agent_notes_$conversationId"
    fun get(): String = AppPrefs.get(context).getString(key, "").orEmpty()
    fun set(value: String) {
        AppPrefs.get(context).edit().putString(key, value.take(MAX_NOTE_CHARS)).apply()
    }

    companion object { const val MAX_NOTE_CHARS = 6000 }
}

class TaskNotesTool(private val store: TaskNotesStore) : AgentTool {
    override val name = "set_task_notes"
    override val description = "Save concise facts, progress, file paths, test results, or outstanding tasks for later agent iterations."
    override val permission = ToolPermission.WORKSPACE_WRITE
    override fun parameters() = objectSchema(
        JSONObject().put("notes", stringSchema("Complete current persistent task notes; replaces prior notes")),
        listOf("notes")
    )
    override fun execute(arguments: JSONObject): ToolResult {
        if (!arguments.has("notes")) return ToolResult.failure("Missing notes")
        val notes = arguments.optString("notes")
        store.set(notes)
        return ToolResult(true, "Saved ${notes.length.coerceAtMost(TaskNotesStore.MAX_NOTE_CHARS)} characters of task notes")
    }
}
