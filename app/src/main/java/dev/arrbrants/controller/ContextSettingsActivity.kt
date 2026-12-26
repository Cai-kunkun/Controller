package dev.arrbrants.controller

import android.os.Bundle
import com.google.android.material.appbar.MaterialToolbar
import com.google.android.material.textfield.TextInputEditText
import dev.arrbrants.controller.data.AppPrefs

class ContextSettingsActivity : AutoSaveSettingsActivity() {

    private lateinit var etContext: TextInputEditText
    private lateinit var etAgentLimit: TextInputEditText

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_context_settings)

        findViewById<MaterialToolbar>(R.id.toolbar).setNavigationOnClickListener { finish() }
        etContext = findViewById(R.id.etContext)
        etContext.setText(AppPrefs.contextWindow(this).toString())
        etAgentLimit = findViewById(R.id.etAgentLimit)
        etAgentLimit.setText(AppPrefs.agentMaxToolCalls(this).toString())
    }

    override fun save() {
        if (!::etContext.isInitialized) return
        val value = etContext.text.toString().trim().toIntOrNull()
            ?.coerceIn(AppPrefs.MIN_CONTEXT_WINDOW, 4_000_000)
            ?: return
        AppPrefs.get(this).edit().putInt(AppPrefs.KEY_CONTEXT_WINDOW, value).apply()
        val maxCalls = etAgentLimit.text.toString().trim().toIntOrNull()?.coerceIn(1, 500)
            ?: AppPrefs.DEFAULT_AGENT_MAX_TOOL_CALLS
        AppPrefs.get(this).edit().putInt(AppPrefs.KEY_AGENT_MAX_TOOL_CALLS, maxCalls).apply()
    }
}
