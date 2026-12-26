package dev.arrbrants.controller.agent

import dev.arrbrants.controller.llm.LlmClient
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import kotlin.math.roundToInt

/**
 * Prompt construction and action parsing for the screenshot -> model ->
 * action loop. Coordinates travel on a 0..1000 scale relative to the
 * screenshot; [toScreenSpace] converts them into real screen pixels.
 */
object AgentProtocol {

    /** How deeply sequences may nest, and how many actions one step may chain. */
    const val MAX_SEQUENCE_DEPTH = 2
    const val MAX_SEQUENCE_ACTIONS = 6

    sealed class Action {
        data class Tap(val x: Int, val y: Int) : Action()
        data class DoubleTap(val x: Int, val y: Int) : Action()
        data class LongPress(val x: Int, val y: Int) : Action()
        data class TapText(val label: String) : Action()
        data class Swipe(val x1: Int, val y1: Int, val x2: Int, val y2: Int, val durationMs: Int) : Action()
        data class Text(val text: String) : Action()
        data class Key(val key: String) : Action()
        data class Wait(val ms: Int) : Action()
        /** Fetches the current screen without touching it, so the model can decide. */
        object Look : Action()
        /** Several actions run in order inside one step. */
        data class Sequence(val steps: List<Action>) : Action()
        data class Done(val summary: String) : Action()
        data class Ask(val question: String) : Action()
    }

    data class Step(val thought: String, val action: Action, val notes: String? = null)

    fun systemPrompt(persona: String = ""): String {
        return dev.arrbrants.controller.agent.harness.HarnessPrompt.system(persona)
    }

    fun stepPrompt(step: Int, lastResult: String?, notes: String?, advice: String?): String {
        val sb = StringBuilder("Step ").append(step).append('.')
        if (!lastResult.isNullOrBlank()) {
            sb.append("\nPrevious action result: ").append(lastResult)
        }
        if (!notes.isNullOrBlank()) {
            sb.append("\nYour notes: ").append(notes)
        }
        if (!advice.isNullOrBlank()) {
            sb.append("\nAdvice: ").append(advice)
        }
        sb.append("\nHere is the current screenshot. Reply with one DSML tool call to keep operating, ")
        sb.append("or with plain text to answer the user and stop.")
        return sb.toString()
    }

    /**
     * Returns the parsed action when the whole reply is a single JSON object
     * (optionally wrapped in a markdown fence), or null for a normal chat reply.
     * DeepSeek can also emit its native DSML tool-call markup even when asked
     * for bare JSON; that is recognised and converted as well.
     */
    fun asActionOrNull(reply: String): Step? {
        // Bare JSON action replies are intentionally no longer accepted.
        // Textual actions must use the DSML envelope; native tool_calls are
        // parsed separately by the Agent Harness.
        return parseDsml(reply)
    }

    /** Parses a native device_action argument object without accepting bare JSON replies. */
    fun stepFromArguments(arguments: JSONObject): Step? = try {
        Step(
            arguments.optString("thought").trim(),
            parseAction(arguments, 1),
            arguments.optString("notes").trim().ifBlank { null }
        )
    } catch (_: IOException) {
        null
    }

    /** Parses every generic DSML invoke block from a textual model response. */
    fun dsmlToolCalls(reply: String): List<LlmClient.ToolCall> {
        if (!containsToolMarkup(reply)) return emptyList()
        val normalized = reply.replace('\uFF5C', '|')
        val calls = ArrayList<LlmClient.ToolCall>()
        for ((index, match) in DSML_INVOKE_BLOCK.findAll(normalized).withIndex()) {
            val name = match.groupValues[1].trim()
            if (name.isBlank()) continue
            val args = JSONObject()
            for (param in DSML_PARAM.findAll(match.groupValues[2])) {
                val key = param.groupValues[1].trim()
                val value = param.groupValues[2].trim()
                if (key.isNotBlank() && !value.contains("<|DSML|", ignoreCase = true)) {
                    args.put(key, value)
                }
            }
            calls.add(LlmClient.ToolCall("dsml_${index}_$name", name, args.toString()))
        }
        return calls
    }

    /** Converts a structured native tool call into a [Step]. */
    fun stepFromToolCalls(calls: List<LlmClient.ToolCall>): Step? {
        val call = calls.firstOrNull { it.name == "device_action" }
            ?: calls.firstOrNull()
            ?: return null
        val obj = try {
            JSONObject(call.arguments)
        } catch (e: Exception) {
            return null
        }
        return try {
            Step(
                obj.optString("thought").trim(),
                parseAction(obj, 1),
                obj.optString("notes").trim().ifBlank { null }
            )
        } catch (e: IOException) {
            null
        }
    }

    /** Serializes structured tool calls back into canonical DSML history. */
    fun toDsml(calls: List<LlmClient.ToolCall>): String {
        if (calls.isEmpty()) return ""
        val sb = StringBuilder()
        sb.append("<｜DSML｜tool_calls>\n")
        for (call in calls) {
            sb.append("<｜DSML｜invoke name=\"").append(call.name).append("\">\n")
            val obj = try {
                JSONObject(call.arguments)
            } catch (e: Exception) {
                null
            }
            if (obj != null) {
                for (key in obj.keys()) {
                    val value = obj.opt(key)
                    if (value == null || value == JSONObject.NULL) continue
                    val isString = value is String
                    sb.append("<｜DSML｜parameter name=\"").append(key)
                        .append("\" string=\"").append(isString).append("\">")
                        .append(value.toString())
                        .append("</｜DSML｜parameter>\n")
                }
            }
            sb.append("</｜DSML｜invoke>\n")
        }
        sb.append("</｜DSML｜tool_calls>")
        return sb.toString()
    }

    /** True for replies that start like a structured action (DSML or JSON). */
    fun looksLikeActionStart(reply: String): Boolean {
        val t = reply.trimStart()
        if (t.startsWith("{") || t.startsWith("```")) return true
        if (t.startsWith("<｜") || t.startsWith("<|")) {
            return t.contains("DSML", ignoreCase = true)
        }
        return false
    }

    /**
     * Strips leaked JSON/DSML from a thought before it is shown in the chat.
     * The model sometimes appends a fenced copy of its own action.
     */
    fun cleanThought(text: String): String {
        if (text.isBlank()) return ""
        var t = text
        val fence = t.indexOf("```")
        if (fence >= 0) t = t.substring(0, fence)
        val fullwidth = t.indexOf("<｜DSML", ignoreCase = true)
        if (fullwidth >= 0) t = t.substring(0, fullwidth)
        val ascii = t.indexOf("<|DSML", ignoreCase = true)
        if (ascii >= 0) t = t.substring(0, ascii)
        return t.trim()
    }

    /** True when a message contains provider tool-call markup. */
    fun containsToolMarkup(text: String): Boolean =
        text.contains("DSML", ignoreCase = true)

    /**
     * Extracts a plugin call from DSML text, e.g.
     * `<｜DSML｜invoke name="plugin_device_report"></｜DSML｜invoke>`.
     */
    fun asPluginCallOrNull(reply: String): LlmClient.ToolCall? {
        return dsmlToolCalls(reply).firstOrNull { it.name.startsWith("plugin_") }
    }

    private val DSML_OPEN = "<\\|{1,2}\\s*DSML\\s*\\|{1,2}"

    private val DSML_PARAM = Regex(
        "$DSML_OPEN\\s*parameter\\b[^>]*?\\bname=\"([^\"]+)\"[^>]*>" +
            "([\\s\\S]*?)</\\|{1,2}\\s*DSML\\s*\\|{1,2}\\s*parameter>",
        RegexOption.IGNORE_CASE
    )

    /** Tolerates the malformed `<｜｜DSML｜｜ invoke name="thought">...` variant. */
    private val DSML_INVOKE = Regex(
        "$DSML_OPEN\\s*invoke\\b[^>]*?\\bname=\"([^\"]+)\"[^>]*>" +
            "([\\s\\S]*?)</\\|{1,2}\\s*DSML\\s*\\|{1,2}\\s*(?:parameter|invoke)>",
        RegexOption.IGNORE_CASE
    )

    /** Whole invoke blocks, used to find plugin calls (empty bodies included). */
    private val DSML_INVOKE_BLOCK = Regex(
        "$DSML_OPEN\\s*invoke\\b[^>]*?\\bname=\"([^\"]+)\"[^>]*>" +
            "([\\s\\S]*?)</\\|{1,2}\\s*DSML\\s*\\|{1,2}\\s*invoke>",
        RegexOption.IGNORE_CASE
    )

    /**
     * Converts DeepSeek's `<｜｜DSML｜｜ parameter name="...">value</...>` blocks
     * into a regular action. Only scalar fields are supported.
     */
    private fun parseDsml(reply: String): Step? {
        if (!containsToolMarkup(reply)) return null
        val normalized = reply.replace('\uFF5C', '|')
        val fields = LinkedHashMap<String, String>()
        for (match in DSML_PARAM.findAll(normalized)) {
            val name = match.groupValues[1].trim()
            val value = match.groupValues[2].trim()
            if (value.contains("<｜DSML", ignoreCase = true) ||
                value.contains("<|DSML", ignoreCase = true)
            ) {
                continue
            }
            fields[name] = value
        }
        // Legacy/malformed variant: the thought is on the invoke tag itself.
        for (match in DSML_INVOKE.findAll(normalized)) {
            val name = match.groupValues[1].trim()
            val value = match.groupValues[2].trim()
            if (name in fields) continue
            if (value.contains("<|DSML|", ignoreCase = true)) continue
            fields[name] = value
        }
        val action = fields["action"]?.trim()?.lowercase().orEmpty()
        if (action.isEmpty()) return null

        val numeric = setOf("x", "y", "x1", "y1", "x2", "y2", "duration", "ms")
        val allowed = numeric + setOf("action", "text", "key", "summary", "question", "steps")
        val obj = JSONObject()
        for ((key, value) in fields) {
            if (key !in allowed) continue
            if (key in numeric) {
                val number = value.trim().toIntOrNull() ?: continue
                obj.put(key, number)
            } else if (key == "steps") {
                runCatching { JSONArray(value) }.getOrNull()?.let { obj.put(key, it) }
            } else {
                obj.put(key, value)
            }
        }
        return try {
            Step(
                fields["thought"].orEmpty().trim(),
                parseAction(obj, 1),
                fields["notes"]?.trim()?.ifBlank { null }
            )
        } catch (e: IOException) {
            null
        }
    }

    fun parse(reply: String): Step {
        val start = reply.indexOf('{')
        val end = reply.lastIndexOf('}')
        if (start < 0 || end <= start) throw IOException("no JSON object found")
        val obj = try {
            JSONObject(reply.substring(start, end + 1))
        } catch (e: Exception) {
            throw IOException("invalid JSON (${e.message})")
        }
        val thought = obj.optString("thought").trim()
        val notes = obj.optString("notes").trim().ifBlank { null }
        return Step(thought, parseAction(obj, 1), notes)
    }

    /** Parses one action object; [depth] guards against runaway nested sequences. */
    private fun parseAction(obj: JSONObject, depth: Int): Action {
        val name = obj.optString("action").trim().lowercase()
        val action = when (name) {
            "tap" -> Action.Tap(need(obj, "x"), need(obj, "y"))
            "double_tap" -> Action.DoubleTap(need(obj, "x"), need(obj, "y"))
            "long_press" -> Action.LongPress(need(obj, "x"), need(obj, "y"))
            "tap_text" -> Action.TapText(requireText(obj, "text"))
            "swipe" -> Action.Swipe(
                need(obj, "x1"), need(obj, "y1"), need(obj, "x2"), need(obj, "y2"),
                obj.optInt("duration", 300).coerceIn(50, 3000)
            )
            "text" -> Action.Text(requireText(obj, "text"))
            "key" -> Action.Key(requireText(obj, "key"))
            "wait" -> Action.Wait(obj.optInt("ms", 1000).coerceIn(0, 5000))
            "look" -> Action.Look
            "sequence" -> Action.Sequence(parseSequence(obj.optJSONArray("steps"), depth))
            "done" -> Action.Done(obj.optString("summary").ifBlank { "task finished" })
            "ask" -> Action.Ask(obj.optString("question").ifBlank { "need more information" })
            else -> throw IOException("unknown action '$name'")
        }
        if (depth > 1 && (action is Action.Done || action is Action.Ask)) {
            throw IOException("\"$name\" must be the only action in a reply, not part of a sequence")
        }
        return action
    }

    private fun parseSequence(arr: JSONArray?, depth: Int): List<Action> {
        if (depth > MAX_SEQUENCE_DEPTH) {
            throw IOException("sequences nested more than $MAX_SEQUENCE_DEPTH levels deep")
        }
        if (arr == null || arr.length() == 0) {
            throw IOException("sequence needs a non-empty \"steps\" array")
        }
        if (arr.length() > MAX_SEQUENCE_ACTIONS) {
            throw IOException("sequence has ${arr.length()} actions, the limit is $MAX_SEQUENCE_ACTIONS")
        }
        val out = ArrayList<Action>(arr.length())
        for (i in 0 until arr.length()) {
            val child = try {
                arr.optJSONObject(i)
            } catch (e: Exception) {
                throw IOException("sequence step ${i + 1} is not a JSON object")
            } ?: throw IOException("sequence step ${i + 1} is not a JSON object")
            out.add(parseAction(child, depth + 1))
        }
        return out
    }

    fun toScreenSpace(step: Step, shot: ScreenCapture.Shot): Step =
        Step(step.thought, map(step.action, shot), step.notes)

    /** Converts an action (and everything nested in it) to real screen pixels. */
    private fun map(action: Action, shot: ScreenCapture.Shot): Action = when (action) {
        is Action.Tap -> Action.Tap(px(action.x, shot.screenWidth), px(action.y, shot.screenHeight))
        is Action.DoubleTap -> Action.DoubleTap(px(action.x, shot.screenWidth), px(action.y, shot.screenHeight))
        is Action.LongPress -> Action.LongPress(px(action.x, shot.screenWidth), px(action.y, shot.screenHeight))
        is Action.Swipe -> Action.Swipe(
            px(action.x1, shot.screenWidth), px(action.y1, shot.screenHeight),
            px(action.x2, shot.screenWidth), px(action.y2, shot.screenHeight),
            action.durationMs
        )
        is Action.Sequence -> Action.Sequence(action.steps.map { map(it, shot) })
        else -> action
    }

    fun describe(action: Action): String = when (action) {
        is Action.Tap -> "tap (${action.x}, ${action.y})"
        is Action.DoubleTap -> "double_tap (${action.x}, ${action.y})"
        is Action.LongPress -> "long_press (${action.x}, ${action.y})"
        is Action.TapText -> "tap_text \"${action.label}\""
        is Action.Swipe -> "swipe (${action.x1}, ${action.y1}) -> (${action.x2}, ${action.y2})"
        is Action.Text -> "type \"${action.text}\""
        is Action.Key -> "key ${action.key}"
        is Action.Wait -> "wait ${action.ms}ms"
        is Action.Look -> "look at the screen"
        is Action.Sequence ->
            "sequence of ${action.steps.size} [" +
                action.steps.joinToString(", ") { describe(it) } + "]"
        is Action.Done -> "done: ${action.summary}"
        is Action.Ask -> "ask: ${action.question}"
    }

    fun keyCode(name: String): String? = when (name.trim().lowercase()) {
        "back" -> "KEYCODE_BACK"
        "home" -> "KEYCODE_HOME"
        "enter" -> "KEYCODE_ENTER"
        "recents", "app_switch", "overview" -> "KEYCODE_APP_SWITCH"
        else -> null
    }

    /** Coarse fingerprint of an action, used to detect stuck loops. */
    fun actionSignature(action: Action): String = when (action) {
        is Action.Tap -> "tap:${action.x / 150},${action.y / 300}"
        is Action.DoubleTap -> "double_tap:${action.x / 150},${action.y / 300}"
        is Action.LongPress -> "long_press:${action.x / 150},${action.y / 300}"
        is Action.TapText -> "tap_text:${action.label}"
        is Action.Swipe -> "swipe:${action.x1 / 200}:${if (action.y2 > action.y1) "down" else "up"}"
        is Action.Text -> "text:${action.text.take(20)}"
        is Action.Key -> "key:${action.key}"
        is Action.Wait -> "wait"
        is Action.Look -> "look"
        // A repeated whole chain counts as one repeated step: the sequence
        // fingerprint covers its elements, so a stuck chain still trips the guard.
        is Action.Sequence -> "seq:" + action.steps.joinToString(",") { actionSignature(it) }
        is Action.Done -> "done"
        is Action.Ask -> "ask"
    }

    /** Text entry and semantically destructive controls must be confirmed by the user. */
    fun requiresConfirmation(action: Action): Boolean = when (action) {
        is Action.Text -> true
        is Action.Key -> action.key.equals("enter", ignoreCase = true)
        is Action.TapText -> listOf(
            "send", "delete", "remove", "purchase", "buy", "pay", "transfer",
            "submit", "confirm", "post", "publish", "取消", "删除", "发送", "付款", "支付", "转账", "提交"
        ).any { action.label.contains(it, ignoreCase = true) }
        is Action.Sequence -> action.steps.any(::requiresConfirmation)
        else -> false
    }

    fun containsTextInput(action: Action): Boolean = when (action) {
        is Action.Text -> true
        is Action.Sequence -> action.steps.any(::containsTextInput)
        else -> false
    }

    private fun need(obj: JSONObject, key: String): Int {
        if (!obj.has(key)) throw IOException("missing field '$key'")
        val value = obj.optInt(key, Int.MIN_VALUE)
        if (value == Int.MIN_VALUE) throw IOException("bad field '$key'")
        return value
    }

    private fun requireText(obj: JSONObject, key: String): String {
        val value = obj.optString(key)
        if (value.isBlank()) throw IOException("missing field '$key'")
        return value
    }

    private fun px(v: Int, extent: Int): Int =
        ((v / 1000f) * extent).roundToInt().coerceIn(0, extent - 1)
}
