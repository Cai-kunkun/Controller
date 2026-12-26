package dev.arrbrants.controller.agent.harness

import android.content.Context
import android.util.Base64
import dev.arrbrants.controller.agent.ActionExecutor
import dev.arrbrants.controller.agent.AgentProtocol
import dev.arrbrants.controller.agent.ScreenCapture
import org.json.JSONObject

class DeviceActionTool(
    private val context: Context,
    private val executor: ActionExecutor,
    private val isStopped: () -> Boolean
) : AgentTool {
    override val name = "device_action"
    override val description = "Inspect and operate the Android device UI. Coordinates use a 0..1000 screen scale."
    override val permission = ToolPermission.DEVICE

    override fun parameters(): JSONObject = JSONObject().apply {
        put("type", "object")
        put("properties", JSONObject()
            .put("thought", stringSchema("Short reason for the action"))
            .put("action", JSONObject().put("type", "string").put("enum", org.json.JSONArray(listOf(
                "look", "tap", "double_tap", "long_press", "tap_text", "swipe", "text", "key", "wait", "done", "ask", "sequence"
            ))))
            .put("x", intSchema("Tap X on a 0..1000 screen scale"))
            .put("y", intSchema("Tap Y on a 0..1000 screen scale"))
            .put("x1", intSchema("Swipe start X on a 0..1000 scale"))
            .put("y1", intSchema("Swipe start Y on a 0..1000 scale"))
            .put("x2", intSchema("Swipe end X on a 0..1000 scale"))
            .put("y2", intSchema("Swipe end Y on a 0..1000 scale"))
            .put("duration", intSchema("Swipe duration in ms"))
            .put("text", stringSchema("Text to type or accessibility label to tap"))
            .put("key", stringSchema("back, home, enter, or recents"))
            .put("ms", intSchema("Wait time in milliseconds"))
            .put("summary", stringSchema("Completion summary for done"))
            .put("question", stringSchema("Question for ask"))
            .put("notes", stringSchema("Persistent task notes"))
            .put("steps", JSONObject()
                .put("type", "array")
                .put("description", "Ordered sequence steps for action=sequence")
                .put("items", JSONObject()
                    .put("type", "object")
                    .put("properties", JSONObject()
                        .put("action", stringSchema("tap, tap_text, text, key, wait, swipe, double_tap, long_press"))
                        .put("x", intSchema("X on 0..1000 scale"))
                        .put("y", intSchema("Y on 0..1000 scale"))
                        .put("x1", intSchema("Swipe start X"))
                        .put("y1", intSchema("Swipe start Y"))
                        .put("x2", intSchema("Swipe end X"))
                        .put("y2", intSchema("Swipe end Y"))
                        .put("duration", intSchema("Swipe duration in ms"))
                        .put("text", stringSchema("Text or accessibility label"))
                        .put("key", stringSchema("Key name"))
                        .put("ms", intSchema("Wait duration")))
                    .put("required", org.json.JSONArray(listOf("action"))))))
        put("required", org.json.JSONArray(listOf("action")))
    }

    override fun needsConfirmation(arguments: JSONObject): Boolean =
        AgentProtocol.stepFromArguments(arguments)?.action?.let(AgentProtocol::requiresConfirmation) ?: false

    override fun execute(arguments: JSONObject): ToolResult {
        if (isStopped()) return ToolResult.failure("Task cancelled")
        val step = AgentProtocol.stepFromArguments(arguments)
            ?: return ToolResult.failure("Invalid device_action arguments")
        val shot = ScreenCapture.capture()
        val action = AgentProtocol.toScreenSpace(step, shot).action
        var actionFailure: String? = null
        val output = when (action) {
            is AgentProtocol.Action.Done -> "Task complete: ${action.summary}"
            is AgentProtocol.Action.Ask -> "Need user input: ${action.question}"
            AgentProtocol.Action.Look -> "Captured current screen"
            else -> {
                val failure = executor.execute(action)
                actionFailure = failure
                if (failure == null) AgentProtocol.describe(step.action) else "Action failed: $failure"
            }
        }
        val after = if (action is AgentProtocol.Action.Done || action is AgentProtocol.Action.Ask) shot
            else runCatching { ScreenCapture.capture() }.getOrElse { shot }
        val screenshotPath = runCatching {
            ScreenCapture.saveShot(context, System.currentTimeMillis(), after.jpeg)
        }.getOrNull()
        val image = "data:image/jpeg;base64," + Base64.encodeToString(after.jpeg, Base64.NO_WRAP)
        return ToolResult(
            ok = actionFailure == null,
            output = output + screenshotPath?.let { "\nScreenshot saved: $it" }.orEmpty() +
                step.notes?.let { "\nNotes: $it" }.orEmpty(),
            error = actionFailure,
            imageDataUrls = listOf(image),
            imagePath = screenshotPath,
            completedTask = action is AgentProtocol.Action.Done
        )
    }
}
