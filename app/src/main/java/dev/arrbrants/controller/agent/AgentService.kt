package dev.arrbrants.controller.agent

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import dev.arrbrants.controller.MainActivity
import dev.arrbrants.controller.R
import dev.arrbrants.controller.agent.harness.AgentRuntime
import dev.arrbrants.controller.agent.harness.AgentTool
import dev.arrbrants.controller.agent.harness.ToolPermission
import dev.arrbrants.controller.data.AppPrefs
import dev.arrbrants.controller.data.ChatMessage
import dev.arrbrants.controller.data.ConversationStore
import dev.arrbrants.controller.llm.LlmClient
import org.json.JSONObject

/** Foreground task host. Agent orchestration and tools are implemented by AgentRuntime. */
class AgentService : Service() {
    companion object {
        private const val CHANNEL_ID = "agent"
        private const val NOTIF_ID = 42
        private const val EXTRA_CONVERSATION = "conversation"
        private const val EXTRA_TOOL_CALLS = "initial_tool_calls"
        const val ACTION_START = "dev.arrbrants.controller.AGENT_START"
        const val ACTION_STOP = "dev.arrbrants.controller.AGENT_STOP"
        const val ACTION_CONFIRM = "dev.arrbrants.controller.AGENT_CONFIRM"

        @Volatile var running = false
            private set
        @Volatile var currentStatus: String = ""
            private set

        private fun status(text: String) { currentStatus = text }

        fun start(context: Context, conversationId: Long, initialToolCalls: List<LlmClient.ToolCall> = emptyList()) {
            val encoded = ArrayList(initialToolCalls.map { call ->
                JSONObject().put("id", call.id).put("name", call.name).put("arguments", call.arguments).toString()
            })
            ContextCompat.startForegroundService(
                context,
                Intent(context, AgentService::class.java)
                    .setAction(ACTION_START)
                    .putExtra(EXTRA_CONVERSATION, conversationId)
                    .putStringArrayListExtra(EXTRA_TOOL_CALLS, encoded)
            )
        }

        fun stop(context: Context) {
            if (!running) {
                (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(NOTIF_ID)
                return
            }
            context.startService(Intent(context, AgentService::class.java).setAction(ACTION_STOP))
        }
    }

    @Volatile private var stopRequested = false
    @Volatile private var confirmationRequested = false
    @Volatile private var confirmationGranted = false
    @Volatile private var worker: Thread? = null
    @Volatile private var runtime: AgentRuntime? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val confirmationLock = Object()
    private var overlay: AgentOverlay? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopRequested = true
                status(getString(R.string.agent_stopping))
                synchronized(confirmationLock) { confirmationLock.notifyAll() }
                runtime?.cancel()
                LlmClient.cancelActiveRequest()
                Shell.cancelActive()
                worker?.interrupt()
                if (running) updateNotification(getString(R.string.agent_stopping)) else stopSelf()
            }
            ACTION_CONFIRM -> synchronized(confirmationLock) {
                confirmationGranted = true
                confirmationLock.notifyAll()
            }
            else -> {
                val conversationId = intent?.getLongExtra(EXTRA_CONVERSATION, -1L) ?: -1L
                if (conversationId < 0 || running) {
                    stopSelf()
                    return START_NOT_STICKY
                }
                running = true
                stopRequested = false
                status(getString(R.string.agent_starting))
                createChannel()
                startForeground(NOTIF_ID, buildNotification(getString(R.string.agent_starting)))
                val initialCalls = intent?.getStringArrayListExtra(EXTRA_TOOL_CALLS).orEmpty().mapNotNull { raw ->
                    runCatching {
                        JSONObject(raw).let {
                            LlmClient.ToolCall(it.getString("id"), it.getString("name"), it.getString("arguments"))
                        }
                    }.getOrNull()
                }
                worker = Thread({ runHarness(conversationId, initialCalls) }, "controller-agent").apply { start() }
            }
        }
        return START_NOT_STICKY
    }

    private fun runHarness(conversationId: Long, initialCalls: List<LlmClient.ToolCall>) {
        try {
            // Give MainActivity time to leave the foreground before capturing a device screen.
            Thread.sleep(800)
            Shell.begin("foreground")
            if (ensureOverlayPermission()) {
                overlay = AgentOverlay(this).also { it.show() }
            }
            val task = AgentRuntime(
                applicationContext,
                conversationId,
                isCancelled = { stopRequested },
                confirm = ::awaitToolConfirmation,
                onEvent = { text ->
                    currentStatus = text.take(180)
                    updateNotification(text.take(180))
                    overlay?.update(getString(R.string.agent_running, 1), text.take(160), null)
                }
            )
            runtime = task
            task.run(initialCalls)
        } catch (e: Exception) {
            if (!stopRequested) {
                ConversationStore.append(
                    AppPrefs.get(this), conversationId,
                    ChatMessage("assistant", getString(R.string.agent_error, e.message ?: "unknown error")),
                    getString(R.string.agent_chat_title)
                )
            }
        } finally {
            runtime = null
            running = false
            status("")
            stopRequested = false
            confirmationRequested = false
            confirmationGranted = false
            worker = null
            overlay?.let { current -> mainHandler.postDelayed({ current.dismiss() }, 3500) }
            updateNotification(getString(R.string.agent_finished), ongoing = false)
            stopForeground(STOP_FOREGROUND_DETACH)
            stopSelf()
        }
    }

    private fun awaitToolConfirmation(tool: AgentTool, arguments: JSONObject): Boolean {
        synchronized(confirmationLock) {
            confirmationRequested = true
            confirmationGranted = false
            val details = when (tool.permission) {
                ToolPermission.TERMINAL -> "${tool.name} · ${Shell.currentMode()}: ${arguments.optString("command", arguments.optString("session_id"))}"
                ToolPermission.WORKSPACE_WRITE -> "${tool.name}: ${arguments.optString("path", arguments.optString("destination"))}"
                else -> "${tool.name}: ${arguments.toString().take(100)}"
            }
            val shortDetails = details.replace(Regex("\\s+"), " ").take(110)
            updateNotification(getString(R.string.agent_confirm_action, shortDetails))
            overlay?.update(getString(R.string.agent_confirm_title), shortDetails, null)
            overlay?.setConfirmationVisible(true) {
                synchronized(confirmationLock) {
                    confirmationGranted = true
                    confirmationLock.notifyAll()
                }
            }
            while (!confirmationGranted && !stopRequested) {
                try {
                    confirmationLock.wait()
                } catch (_: InterruptedException) {
                    if (stopRequested) break
                }
            }
            overlay?.setConfirmationVisible(false)
            confirmationRequested = false
            return confirmationGranted && !stopRequested
        }
    }

    private fun ensureOverlayPermission(): Boolean {
        return Settings.canDrawOverlays(this)
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, getString(R.string.agent_channel), NotificationManager.IMPORTANCE_LOW)
            )
        }
    }

    private fun buildNotification(text: String, ongoing: Boolean = true): Notification {
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val stop = PendingIntent.getService(
            this, 1, Intent(this, AgentService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_agent)
            .setContentTitle(getString(R.string.agent_notif_title))
            .setContentText(text)
            .setOngoing(ongoing)
            .setOnlyAlertOnce(true)
            .setContentIntent(open)
            .addAction(0, getString(R.string.agent_stop), stop)
        if (confirmationRequested) {
            val confirm = PendingIntent.getService(
                this, 2, Intent(this, AgentService::class.java).setAction(ACTION_CONFIRM),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            builder.addAction(0, getString(R.string.agent_confirm_button), confirm)
        }
        return builder.build()
    }

    private fun updateNotification(text: String, ongoing: Boolean = true) {
        (getSystemService(NOTIFICATION_SERVICE) as NotificationManager)
            .notify(NOTIF_ID, buildNotification(text, ongoing))
    }
}
