package dev.arrbrants.controller

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import dev.arrbrants.controller.agent.harness.AgentTool
import dev.arrbrants.controller.agent.harness.AgentToolRegistry
import dev.arrbrants.controller.agent.harness.ConfirmationPolicy
import dev.arrbrants.controller.agent.harness.HarnessToolCatalog
import dev.arrbrants.controller.agent.harness.ToolPermission
import dev.arrbrants.controller.agent.harness.ToolResult
import dev.arrbrants.controller.agent.harness.WorkspaceStore
import dev.arrbrants.controller.agent.harness.WorkspaceTools
import dev.arrbrants.controller.agent.harness.TerminalSessionStore
import dev.arrbrants.controller.agent.RootShell
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.io.File

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class HarnessTest {

    @Test
    fun registryReturnsStructuredErrorsForMalformedAndUnknownCalls() {
        val registry = AgentToolRegistry(listOf(EchoTool()))
        assertFalse(registry.execute(dev.arrbrants.controller.llm.LlmClient.ToolCall("1", "echo", "{" )).ok)
        assertFalse(registry.execute(dev.arrbrants.controller.llm.LlmClient.ToolCall("2", "missing", "{}" )).ok)
        assertEquals("hello", registry.execute(
            dev.arrbrants.controller.llm.LlmClient.ToolCall("3", "echo", """{"value":"hello"}""")
        ).output)
    }

    @Test
    fun writesAndReadsOnlyInsideWorkspace() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val root = WorkspaceStore.root(context)
        root.deleteRecursively()
        val tools = WorkspaceTools(context).all().associateBy { it.name }
        val write = tools.getValue("write_file").execute(
            JSONObject().put("path", "src/Main.kt").put("content", "fun main() = println(1)")
        )
        assertTrue(write.ok)
        assertTrue(File(root, "src/Main.kt").readText().contains("println(1)"))
        val registry = AgentToolRegistry(WorkspaceTools(context).all())
        val escaped = registry.execute(
            dev.arrbrants.controller.llm.LlmClient.ToolCall(
                "escape", "read_file", """{"path":"../outside"}"""
            )
        )
        assertFalse(escaped.ok)
        val read = tools.getValue("read_file").execute(JSONObject().put("path", "src/Main.kt"))
        assertTrue(read.output.contains("fun main()"))
        root.deleteRecursively()
    }

    @Test
    fun harnessDefinitionsExposeFilesystemTerminalAndDeviceTools() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val names = HarnessToolCatalog.definitions(context).map { it.name }
        assertTrue(names.contains("read_file"))
        assertTrue(names.contains("write_file"))
        assertTrue(names.contains("run_command"))
        assertTrue(names.contains("start_process"))
        assertTrue(names.contains("device_action"))
    }

    @Test
    fun terminalSessionsRetainOutputAndIndependentStatus() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val root = WorkspaceStore.root(context).apply { mkdirs() }
        val sessions = TerminalSessionStore(context, root, commandRunner = { command, _, _, onOutput ->
            onOutput("out:$command", "")
            RootShell.Result(0, "out:$command", "")
        })
        val first = sessions.start("first", ".", 5000)
        val second = sessions.start("second", ".", 5000)
        val deadline = System.currentTimeMillis() + 3000
        while ((sessions.get(first.id)?.running == true || sessions.get(second.id)?.running == true) &&
            System.currentTimeMillis() < deadline
        ) Thread.sleep(10)
        assertEquals(0, sessions.get(first.id)?.exitCode)
        assertEquals(0, sessions.get(second.id)?.exitCode)
        assertTrue(sessions.output(first.id)?.stdout?.contains("out:") == true)
        assertTrue(sessions.output(first.id)?.stdout?.contains("first") == true)
        assertTrue(sessions.output(second.id)?.stdout?.contains("out:") == true)
        assertTrue(sessions.output(second.id)?.stdout?.contains("second") == true)
    }

    private class EchoTool : AgentTool {
        override val name = "echo"
        override val description = "Return supplied text"
        override val permission = ToolPermission.WORKSPACE_READ
        override val confirmation = ConfirmationPolicy.NEVER
        override fun parameters() = JSONObject()
        override fun execute(arguments: JSONObject) = ToolResult(true, arguments.optString("value"))
    }
}
