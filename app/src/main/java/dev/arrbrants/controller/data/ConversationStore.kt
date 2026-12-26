package dev.arrbrants.controller.data

import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONObject

/**
 * Persists each conversation independently in SharedPreferences, with a small
 * ordered index. Older single-blob history is migrated on first access.
 *
 * Access is guarded by [LOCK] because the agent foreground service appends
 * step messages while the UI may be saving state at the same time.
 */
object ConversationStore {

    data class Conversation(
        val id: Long,
        val title: String,
        val messages: MutableList<ChatMessage>
    )

    private const val KEY_CONVERSATIONS = "conversations_json"
    private const val KEY_INDEX = "conversation_index_v2"
    private const val KEY_PREFIX = "conversation_v2_"
    private val LOCK = Any()

    fun loadAll(prefs: SharedPreferences): MutableList<Conversation> =
        synchronized(LOCK) {
            migrateLegacyIfNeeded(prefs)
            val ids = loadIndex(prefs)
            val result = mutableListOf<Conversation>()
            for (id in ids) {
                loadConversation(prefs, id)?.let(result::add)
            }
            result
        }

    fun saveAll(prefs: SharedPreferences, conversations: List<Conversation>) {
        synchronized(LOCK) {
            migrateLegacyIfNeeded(prefs)
            val newIds = conversations.map { it.id }
            val oldIds = loadIndex(prefs)
            val editor = prefs.edit()
            for (id in oldIds) {
                if (id !in newIds) editor.remove(key(id))
            }
            for (conversation in conversations) {
                editor.putString(key(conversation.id), encodeConversation(conversation).toString())
            }
            editor.putString(KEY_INDEX, JSONArray(newIds).toString()).apply()
        }
    }

    /** Saves one conversation without rewriting unrelated history. */
    fun saveConversation(prefs: SharedPreferences, conversation: Conversation) = synchronized(LOCK) {
        migrateLegacyIfNeeded(prefs)
        val ids = loadIndex(prefs).toMutableList()
        ids.remove(conversation.id)
        ids.add(0, conversation.id)
        prefs.edit()
            .putString(key(conversation.id), encodeConversation(conversation).toString())
            .putString(KEY_INDEX, JSONArray(ids).toString())
            .apply()
    }

    fun deleteConversation(prefs: SharedPreferences, conversationId: Long) = synchronized(LOCK) {
        migrateLegacyIfNeeded(prefs)
        val ids = loadIndex(prefs).filterNot { it == conversationId }
        prefs.edit()
            .remove(key(conversationId))
            .putString(KEY_INDEX, JSONArray(ids).toString())
            .apply()
    }

    /** Appends one message atomically, creating the conversation if needed. */
    fun append(
        prefs: SharedPreferences,
        conversationId: Long,
        message: ChatMessage,
        defaultTitle: String
    ) = synchronized(LOCK) {
        migrateLegacyIfNeeded(prefs)
        val conversation = loadConversation(prefs, conversationId)
            ?: Conversation(conversationId, defaultTitle, mutableListOf())
        conversation.messages.add(message)
        val ids = loadIndex(prefs).toMutableList()
        ids.remove(conversationId)
        ids.add(0, conversationId)
        prefs.edit()
            .putString(key(conversationId), encodeConversation(conversation).toString())
            .putString(KEY_INDEX, JSONArray(ids).toString())
            .apply()
    }

    private fun key(id: Long): String = "$KEY_PREFIX$id"

    private fun loadIndex(prefs: SharedPreferences): List<Long> {
        val raw = prefs.getString(KEY_INDEX, null) ?: return emptyList()
        return try {
            val arr = JSONArray(raw)
            List(arr.length()) { arr.getLong(it) }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun loadConversation(prefs: SharedPreferences, id: Long): Conversation? {
        val raw = prefs.getString(key(id), null) ?: return null
        return try {
            decodeConversation(JSONObject(raw))
        } catch (_: Exception) {
            null
        }
    }

    private fun migrateLegacyIfNeeded(prefs: SharedPreferences) {
        if (prefs.contains(KEY_INDEX)) return
        val legacy = doLoad(prefs)
        if (legacy.isEmpty()) {
            prefs.edit().putString(KEY_INDEX, "[]").remove(KEY_CONVERSATIONS).apply()
            return
        }
        val editor = prefs.edit()
        for (conversation in legacy) {
            editor.putString(key(conversation.id), encodeConversation(conversation).toString())
        }
        editor.putString(KEY_INDEX, JSONArray(legacy.map { it.id }).toString())
            .remove(KEY_CONVERSATIONS)
            .apply()
    }

    private fun doLoad(prefs: SharedPreferences): MutableList<Conversation> {
        val result = mutableListOf<Conversation>()
        val raw = prefs.getString(KEY_CONVERSATIONS, null) ?: return result
        try {
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                result.add(decodeConversation(arr.getJSONObject(i)))
            }
        } catch (e: Exception) {
            // Corrupted store: start fresh rather than crash.
        }
        return result
    }

    private fun decodeConversation(obj: JSONObject): Conversation {
        val msgs = mutableListOf<ChatMessage>()
        val msgArr = obj.getJSONArray("messages")
        for (j in 0 until msgArr.length()) {
            val m = msgArr.getJSONObject(j)
            val attachments = mutableListOf<Attachment>()
            val attArr = m.optJSONArray("attachments")
            if (attArr != null) {
                for (k in 0 until attArr.length()) {
                    val a = attArr.getJSONObject(k)
                    attachments.add(
                        Attachment(
                            a.getString("path"),
                            a.getString("name"),
                            a.optString("mime", "application/octet-stream"),
                            a.optLong("size", 0)
                        )
                    )
                }
            }
            msgs.add(
                ChatMessage(
                    m.getString("role"),
                    m.getString("content"),
                    if (m.has("imagePath")) m.getString("imagePath") else null,
                            attachments,
                            if (m.has("rawContent")) m.getString("rawContent") else null,
                            if (m.has("reasoning")) m.getString("reasoning") else null,
                            eventType = m.optString("eventType").ifBlank { null },
                            eventTitle = m.optString("eventTitle").ifBlank { null },
                            eventStatus = m.optString("eventStatus").ifBlank { null }
                )
            )
        }
        return Conversation(obj.getLong("id"), obj.getString("title"), msgs)
    }

    private fun encodeConversation(c: Conversation): JSONObject {
        val msgArr = JSONArray()
        for (m in c.messages) {
            val msg = JSONObject().put("role", m.role).put("content", m.content)
            if (m.imagePath != null) msg.put("imagePath", m.imagePath)
            if (m.rawContent != null) msg.put("rawContent", m.rawContent)
            if (m.reasoning != null) msg.put("reasoning", m.reasoning)
            m.eventType?.let { msg.put("eventType", it) }
            m.eventTitle?.let { msg.put("eventTitle", it) }
            m.eventStatus?.let { msg.put("eventStatus", it) }
            if (m.attachments.isNotEmpty()) {
                val attArr = JSONArray()
                for (a in m.attachments) {
                    attArr.put(
                        JSONObject()
                            .put("path", a.path)
                            .put("name", a.name)
                            .put("mime", a.mime)
                            .put("size", a.size)
                    )
                }
                msg.put("attachments", attArr)
            }
            msgArr.put(msg)
        }
        return JSONObject()
            .put("id", c.id)
            .put("title", c.title)
            .put("messages", msgArr)
    }

}
