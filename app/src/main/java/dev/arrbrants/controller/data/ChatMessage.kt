package dev.arrbrants.controller.data

data class ChatMessage(
    val role: String,
    val content: String,
    /** Optional screenshot stored under filesDir (e.g. "shots/1_1699999999.jpg"). */
    val imagePath: String? = null,
    /** Files the user attached to this message. */
    val attachments: List<Attachment> = emptyList(),
    /**
     * Raw provider reply (for actions: the DSML block). Kept out of the UI but
     * fed back to the model so it sees its own native tool-call format.
     */
    val rawContent: String? = null,
    /** DeepSeek chain of thought, shown collapsed above the reply. */
    val reasoning: String? = null,
    /** Streaming-only: whether the thinking block is expanded in the UI. */
    val reasoningExpanded: Boolean = false,
    /** Agent timeline event: tool/status/error. Empty for regular chat messages. */
    val eventType: String? = null,
    /** Short title such as "run_command" or "Workspace updated". */
    val eventTitle: String? = null,
    /** Structured execution state shown in the Agent timeline. */
    val eventStatus: String? = null
)
