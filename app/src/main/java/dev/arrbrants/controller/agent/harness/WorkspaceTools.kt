package dev.arrbrants.controller.agent.harness

import android.content.Context
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.util.Locale

class WorkspaceTools(private val context: Context) {
    private val root: File get() = WorkspaceStore.root(context).canonicalFile

    fun all(): List<AgentTool> = listOf(
        ListFilesTool(), ReadFileTool(), WriteFileTool(), EditFileTool(), DeleteFileTool(),
        CreateDirectoryTool(), MoveFileTool(), CopyFileTool(), SearchFilesTool(), SearchContentTool()
    )

    private abstract inner class WorkspaceTool : AgentTool {
        override val permission = ToolPermission.WORKSPACE_READ

        protected fun path(args: JSONObject, key: String = "path"): File {
            val requested = args.optString(key).trim().ifBlank { "." }
            val candidate = File(root, requested).canonicalFile
            if (!candidate.path.startsWith(root.path + File.separator) && candidate != root) {
                throw IOException("Path is outside the selected workspace")
            }
            return candidate
        }

        protected fun relative(file: File): String = file.relativeTo(root).invariantSeparatorsPath
        protected fun ok(text: String) = ToolResult(true, text)
        protected fun required(args: JSONObject, key: String): String = args.optString(key)
            .takeIf { it.isNotEmpty() } ?: throw IOException("Missing '$key'")

        protected fun ensureParent(file: File) {
            val parent = file.parentFile ?: throw IOException("Workspace root has no parent")
            if (!parent.isDirectory && !parent.mkdirs()) {
                throw IOException("Cannot create parent directory")
            }
        }
    }

    private inner class ListFilesTool : WorkspaceTool() {
        override val name = "list_files"
        override val description = "List files and directories in the selected project workspace."
        override fun parameters() = objectSchema(
            JSONObject().put("path", stringSchema("Workspace-relative directory, default ."))
                .put("limit", intSchema("Maximum entries, 1..300"))
        )
        override fun execute(arguments: JSONObject): ToolResult {
            val dir = path(arguments)
            if (!dir.isDirectory) return ToolResult.failure("Not a directory: ${relative(dir)}")
            val limit = arguments.optInt("limit", 150).coerceIn(1, 300)
            val entries = dir.listFiles()?.sortedWith(compareBy<File>({ !it.isDirectory }, { it.name }))
                ?: return ToolResult.failure("Cannot read directory: ${relative(dir)}")
            val lines = entries.take(limit).map {
                val kind = if (it.isDirectory) "dir" else "file"
                "$kind\t${it.name}${if (it.isDirectory) "/" else ""}${if (it.isFile) "\t${it.length()} bytes" else ""}"
            }
            return ok("${relative(dir)} (${entries.size} entries)\n" + lines.joinToString("\n") +
                if (entries.size > limit) "\n… ${entries.size - limit} more" else "")
        }
    }

    private inner class ReadFileTool : WorkspaceTool() {
        override val name = "read_file"
        override val description = "Read a bounded character range from a workspace file. Use offset/limit for large files."
        override fun parameters() = objectSchema(
            JSONObject().put("path", stringSchema("Workspace-relative file path"))
                .put("offset", intSchema("Character offset, default 0"))
                .put("limit", intSchema("Maximum characters, 1..24000")), listOf("path")
        )
        override fun execute(arguments: JSONObject): ToolResult {
            val file = path(arguments)
            if (!file.isFile) return ToolResult.failure("File does not exist: ${relative(file)}")
            if (file.length() > 12L * 1024 * 1024) {
                return ToolResult.failure("File is over 12 MiB; use search_content or a smaller file")
            }
            val text = file.readText(Charsets.UTF_8)
            val offset = arguments.optInt("offset", 0).coerceIn(0, text.length)
            val limit = arguments.optInt("limit", 12_000).coerceIn(1, 24_000)
            val end = (offset + limit).coerceAtMost(text.length)
            return ok("${relative(file)} chars $offset..$end of ${text.length}\n" + text.substring(offset, end) +
                if (end < text.length) "\n… truncated; request offset=$end" else "")
        }
    }

    private inner class WriteFileTool : WorkspaceTool() {
        override val name = "write_file"
        override val description = "Create or replace a workspace file with complete text content."
        override val permission = ToolPermission.WORKSPACE_WRITE
        override val confirmation = ConfirmationPolicy.ALWAYS
        override fun parameters() = objectSchema(
            JSONObject().put("path", stringSchema("Workspace-relative file path"))
                .put("content", stringSchema("Complete UTF-8 file content"))
                .put("overwrite", JSONObject().put("type", "boolean").put("description", "Allow replacing an existing file")),
            listOf("path", "content")
        )
        override fun execute(arguments: JSONObject): ToolResult {
            val file = path(arguments)
            if (file.exists() && !arguments.optBoolean("overwrite", false)) {
                return ToolResult.failure("File exists; set overwrite=true to replace it")
            }
            val content = required(arguments, "content")
            if (content.toByteArray(Charsets.UTF_8).size > MAX_WRITE_BYTES) {
                return ToolResult.failure("Content exceeds the 1 MiB write limit")
            }
            ensureParent(file)
            val temp = File(file.parentFile, file.name + ".controller-tmp")
            temp.writeText(content, Charsets.UTF_8)
            if (!temp.renameTo(file)) {
                temp.delete()
                return ToolResult.failure("Could not atomically replace ${relative(file)}")
            }
            WorkspaceStore.syncFile(context, relative(file))
            return ok("Wrote ${content.length} characters to ${relative(file)}")
        }
    }

    private inner class EditFileTool : WorkspaceTool() {
        override val name = "edit_file"
        override val description = "Replace an exact text block in an existing file; fails if the block is missing or ambiguous."
        override val permission = ToolPermission.WORKSPACE_WRITE
        override val confirmation = ConfirmationPolicy.ALWAYS
        override fun parameters() = objectSchema(
            JSONObject().put("path", stringSchema("Workspace-relative file path"))
                .put("old_text", stringSchema("Exact existing text to replace"))
                .put("new_text", stringSchema("Replacement text; empty string deletes the match"))
                .put("replace_all", JSONObject().put("type", "boolean").put("description", "Replace all matches instead of requiring exactly one")),
            listOf("path", "old_text", "new_text")
        )
        override fun execute(arguments: JSONObject): ToolResult {
            val file = path(arguments)
            if (!file.isFile) return ToolResult.failure("File does not exist: ${relative(file)}")
            if (file.length() > 12L * 1024 * 1024) return ToolResult.failure("File is over 12 MiB")
            val old = required(arguments, "old_text")
            if (!arguments.has("new_text")) return ToolResult.failure("Missing 'new_text'")
            val replacement = arguments.optString("new_text")
            if (old.isEmpty()) return ToolResult.failure("old_text cannot be empty")
            val before = file.readText(Charsets.UTF_8)
            val count = before.windowed(old.length, 1).count { it == old }
            if (count == 0) return ToolResult.failure("Exact old_text was not found in ${relative(file)}")
            if (count > 1 && !arguments.optBoolean("replace_all", false)) {
                return ToolResult.failure("old_text occurs $count times; provide a more specific block or set replace_all=true")
            }
            val after = if (arguments.optBoolean("replace_all", false)) before.replace(old, replacement)
                else before.replaceFirst(old, replacement)
            file.writeText(after, Charsets.UTF_8)
            WorkspaceStore.syncFile(context, relative(file))
            return ok("Edited ${relative(file)}; replaced ${if (arguments.optBoolean("replace_all", false)) count else 1} occurrence(s)")
        }
    }

    private inner class DeleteFileTool : WorkspaceTool() {
        override val name = "delete_file"
        override val description = "Delete a file or an empty directory inside the workspace."
        override val permission = ToolPermission.WORKSPACE_WRITE
        override val confirmation = ConfirmationPolicy.ALWAYS
        override fun parameters() = objectSchema(
            JSONObject().put("path", stringSchema("Workspace-relative file or directory"))
                .put("recursive", JSONObject().put("type", "boolean").put("description", "Allow recursive directory deletion")),
            listOf("path")
        )
        override fun execute(arguments: JSONObject): ToolResult {
            val file = path(arguments)
            if (!file.exists()) return ToolResult.failure("Path does not exist: ${relative(file)}")
            if (file.isDirectory && file.listFiles()?.isNotEmpty() == true && !arguments.optBoolean("recursive", false)) {
                return ToolResult.failure("Refusing to delete a non-empty directory")
            }
            val relativePath = relative(file)
            val deleted = if (file.isDirectory) file.deleteRecursively() else file.delete()
            if (!deleted) return ToolResult.failure("Could not delete $relativePath")
            WorkspaceStore.deleteDocument(context, relativePath)
            return ok("Deleted ${relative(file)}")
        }
    }

    private inner class CreateDirectoryTool : WorkspaceTool() {
        override val name = "create_directory"
        override val description = "Create a workspace directory, including missing parents."
        override val permission = ToolPermission.WORKSPACE_WRITE
        override fun parameters() = objectSchema(JSONObject().put("path", stringSchema("Workspace-relative directory path")), listOf("path"))
        override fun execute(arguments: JSONObject): ToolResult {
            val dir = path(arguments)
            if (dir.isDirectory) return ok("Directory already exists: ${relative(dir)}")
            if (!dir.mkdirs()) return ToolResult.failure("Could not create ${relative(dir)}")
            WorkspaceStore.syncDirectory(context, relative(dir))
            return ok("Created ${relative(dir)}")
        }
    }

    private inner class MoveFileTool : WorkspaceTool() {
        override val name = "move_file"
        override val description = "Move or rename a workspace file or directory."
        override val permission = ToolPermission.WORKSPACE_WRITE
        override val confirmation = ConfirmationPolicy.ALWAYS
        override fun parameters() = objectSchema(
            JSONObject().put("source", stringSchema("Existing workspace-relative path"))
                .put("destination", stringSchema("New workspace-relative path")), listOf("source", "destination")
        )
        override fun execute(arguments: JSONObject): ToolResult {
            val source = path(arguments, "source")
            val destination = path(arguments, "destination")
            if (!source.exists()) return ToolResult.failure("Source does not exist: ${relative(source)}")
            if (destination.exists()) return ToolResult.failure("Destination already exists: ${relative(destination)}")
            ensureParent(destination)
            val from = relative(source)
            return if (source.renameTo(destination)) {
                WorkspaceStore.deleteDocument(context, from)
                if (destination.isFile) WorkspaceStore.syncFile(context, relative(destination))
                else {
                    WorkspaceStore.syncDirectory(context, relative(destination))
                    destination.walkTopDown().filter { it.isFile }.forEach {
                        WorkspaceStore.syncFile(context, relative(it))
                    }
                }
                ok("Moved $from to ${relative(destination)}")
            }
                else ToolResult.failure("Could not move ${relative(source)}")
        }
    }

    private inner class CopyFileTool : WorkspaceTool() {
        override val name = "copy_file"
        override val description = "Copy a file within the workspace."
        override val permission = ToolPermission.WORKSPACE_WRITE
        override val confirmation = ConfirmationPolicy.ALWAYS
        override fun parameters() = objectSchema(
            JSONObject().put("source", stringSchema("Existing workspace-relative file"))
                .put("destination", stringSchema("New workspace-relative file")), listOf("source", "destination")
        )
        override fun execute(arguments: JSONObject): ToolResult {
            val source = path(arguments, "source")
            val destination = path(arguments, "destination")
            if (!source.isFile) return ToolResult.failure("Source file does not exist: ${relative(source)}")
            if (destination.exists()) return ToolResult.failure("Destination already exists: ${relative(destination)}")
            ensureParent(destination)
            source.inputStream().use { input -> destination.outputStream().use { input.copyTo(it) } }
            WorkspaceStore.syncFile(context, relative(destination))
            return ok("Copied ${relative(source)} to ${relative(destination)}")
        }
    }

    private inner class SearchFilesTool : WorkspaceTool() {
        override val name = "search_files"
        override val description = "Find workspace files by a case-insensitive name substring."
        override fun parameters() = objectSchema(
            JSONObject().put("query", stringSchema("File-name substring"))
                .put("path", stringSchema("Starting directory, default ."))
                .put("limit", intSchema("Maximum results, 1..200")), listOf("query")
        )
        override fun execute(arguments: JSONObject): ToolResult {
            val start = path(arguments)
            val query = required(arguments, "query").lowercase(Locale.ROOT)
            val limit = arguments.optInt("limit", 100).coerceIn(1, 200)
            val matches = ArrayList<String>()
            start.walkTopDown().maxDepth(40)
                .filter { it.canonicalPath.startsWith(root.path + File.separator) && it.name.lowercase(Locale.ROOT).contains(query) }
                .take(limit + 1).forEach { matches.add(relative(it)) }
            return ok(matches.take(limit).joinToString("\n").ifBlank { "No matching files" } +
                if (matches.size > limit) "\n… more matches omitted" else "")
        }
    }

    private inner class SearchContentTool : WorkspaceTool() {
        override val name = "search_content"
        override val description = "Search UTF-8 text files for a literal substring and return bounded matching lines."
        override fun parameters() = objectSchema(
            JSONObject().put("query", stringSchema("Literal content substring"))
                .put("path", stringSchema("Starting directory, default ."))
                .put("limit", intSchema("Maximum matching lines, 1..200")), listOf("query")
        )
        override fun execute(arguments: JSONObject): ToolResult {
            val start = path(arguments)
            val query = required(arguments, "query")
            val limit = arguments.optInt("limit", 100).coerceIn(1, 200)
            val output = ArrayList<String>()
            start.walkTopDown().maxDepth(40)
                .filter { it.canonicalPath.startsWith(root.path + File.separator) && it.isFile && it.length() <= 2L * 1024 * 1024 }
                .forEach { file ->
                    if (output.size >= limit) return@forEach
                    val lines = runCatching { file.readLines(Charsets.UTF_8) }.getOrNull() ?: return@forEach
                    lines.forEachIndexed { index, line ->
                        if (line.contains(query, ignoreCase = true) && output.size < limit) {
                            output.add("${relative(file)}:${index + 1}: ${line.take(500)}")
                        }
                    }
                }
            return ok(output.joinToString("\n").ifBlank { "No matching content" })
        }
    }

    private companion object { const val MAX_WRITE_BYTES = 1024 * 1024 }
}
