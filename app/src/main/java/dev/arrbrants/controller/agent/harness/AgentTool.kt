package dev.arrbrants.controller.agent.harness

import org.json.JSONObject

enum class ToolPermission {
    WORKSPACE_READ,
    WORKSPACE_WRITE,
    TERMINAL,
    DEVICE,
    PLUGIN
}

enum class ConfirmationPolicy { NEVER, ALWAYS, DESTRUCTIVE }

data class ToolResult(
    val ok: Boolean,
    val output: String,
    val error: String? = null,
    val imageDataUrls: List<String> = emptyList(),
    val imagePath: String? = null,
    val completedTask: Boolean = false
) {
    fun toJson(): String = JSONObject()
        .put("ok", ok)
        .put("output", output.take(MAX_OUTPUT_CHARS))
        .apply {
            error?.let { put("error", it.take(2000)) }
            imagePath?.let { put("image_path", it) }
        }
        .toString()

    companion object {
        const val MAX_OUTPUT_CHARS = 12_000
        fun failure(message: String) = ToolResult(false, "", message)
    }
}

interface AgentTool {
    val name: String
    val description: String
    val permission: ToolPermission
    val confirmation: ConfirmationPolicy get() = ConfirmationPolicy.NEVER
    fun needsConfirmation(arguments: JSONObject): Boolean = when (confirmation) {
        ConfirmationPolicy.NEVER -> false
        ConfirmationPolicy.ALWAYS -> true
        ConfirmationPolicy.DESTRUCTIVE -> arguments.optBoolean("_destructive", true)
    }
    fun parameters(): JSONObject
    fun execute(arguments: JSONObject): ToolResult
}

internal fun objectSchema(
    properties: JSONObject,
    required: List<String> = emptyList(),
    additionalProperties: Boolean = false
): JSONObject = JSONObject()
    .put("type", "object")
    .put("properties", properties)
    .put("required", org.json.JSONArray(required))
    .put("additionalProperties", additionalProperties)

internal fun stringSchema(description: String): JSONObject = JSONObject()
    .put("type", "string")
    .put("description", description)

internal fun intSchema(description: String): JSONObject = JSONObject()
    .put("type", "integer")
    .put("description", description)

