package dev.arrbrants.controller.agent.harness

import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract
import android.database.Cursor
import android.provider.OpenableColumns
import dev.arrbrants.controller.data.AppPrefs
import java.io.File
import java.io.FileOutputStream
import java.io.FileInputStream
import java.io.IOException
import java.util.ArrayDeque

/** A local mirror that the selected Root/Shizuku/ADB shell backend can also access. */
object WorkspaceStore {
    private const val KEY_URI = "agent_workspace_tree_uri"
    private const val MAX_FILES = 20_000
    private const val MAX_DEPTH = 40
    private const val MAX_FILE_BYTES = 64L * 1024 * 1024

    fun root(context: Context): File = File(
        context.getExternalFilesDir(null) ?: context.filesDir,
        "agent-workspace"
    ).apply { mkdirs() }

    fun uri(context: Context): Uri? = AppPrefs.get(context).getString(KEY_URI, null)?.let(Uri::parse)

    fun label(context: Context): String = uri(context)?.lastPathSegment
        ?.substringAfterLast(':')?.ifBlank { null } ?: root(context).absolutePath

    fun setTree(context: Context, value: Uri) {
        AppPrefs.get(context).edit().putString(KEY_URI, value.toString()).apply()
    }

    /** Imports a SAF-selected project tree into the shell-accessible local mirror. */
    @Throws(IOException::class)
    fun importTree(context: Context): Int {
        val tree = uri(context) ?: throw IOException("Choose a project folder first")
        val rootId = DocumentsContract.getTreeDocumentId(tree)
        val rootDoc = DocumentsContract.buildDocumentUriUsingTree(tree, rootId)
        val targetRoot = root(context).canonicalFile
        val parent = targetRoot.parentFile ?: throw IOException("Workspace parent is unavailable")
        val nonce = System.currentTimeMillis().toString()
        val stagingRoot = File(parent, ".agent-workspace-import-$nonce").apply { mkdirs() }.canonicalFile
        val backupRoot = File(parent, ".agent-workspace-backup-$nonce")
        try {
            var copied = 0
            val queue = ArrayDeque<Node>()
            queue.add(Node(rootDoc, "", 0))
            while (queue.isNotEmpty()) {
                val node = queue.removeFirst()
                if (node.depth > MAX_DEPTH) continue
                val children = listChildren(context, tree, node.uri)
                for (child in children) {
                copied++
                if (copied > MAX_FILES) throw IOException("Workspace contains too many files")
                val name = safeName(child.name)
                val relative = if (node.relative.isEmpty()) name else "${node.relative}/$name"
                val destination = File(stagingRoot, relative).canonicalFile
                if (!isWithin(stagingRoot, destination)) {
                    throw IOException("Workspace path escaped its root")
                }
                if (child.directory) {
                    destination.mkdirs()
                    queue.add(Node(child.uri, relative, node.depth + 1))
                } else {
                    destination.parentFile?.mkdirs()
                    val temp = File(destination.parentFile, destination.name + ".controller-tmp")
                    context.contentResolver.openInputStream(child.uri)?.use { input ->
                        FileOutputStream(temp).use { output ->
                            val buffer = ByteArray(16 * 1024)
                            var total = 0L
                            while (true) {
                                val count = input.read(buffer)
                                if (count < 0) break
                                total += count
                                if (total > MAX_FILE_BYTES) throw IOException("File is too large: $relative")
                                output.write(buffer, 0, count)
                            }
                        }
                    } ?: throw IOException("Cannot read $relative")
                    if (!temp.renameTo(destination)) {
                        temp.delete()
                        throw IOException("Cannot write $relative")
                    }
                }
                }
            }
            if (targetRoot.exists() && !targetRoot.renameTo(backupRoot)) {
                throw IOException("Cannot move existing workspace mirror for replacement")
            }
            if (!stagingRoot.renameTo(targetRoot)) {
                if (backupRoot.exists()) backupRoot.renameTo(targetRoot)
                throw IOException("Cannot install imported workspace mirror")
            }
            backupRoot.deleteRecursively()
            return copied
        } finally {
            stagingRoot.deleteRecursively()
        }
    }

    /** Copies changed local files back to the selected document tree, preserving the tree URI. */
    fun syncBack(context: Context): Int {
        val tree = uri(context) ?: return 0
        val rootId = DocumentsContract.getTreeDocumentId(tree)
        var updated = 0
        root(context).walkTopDown().filter { it.isFile && !it.name.endsWith(".controller-tmp") }
            .forEach { file ->
                val relative = file.relativeTo(root(context)).invariantSeparatorsPath
                val parentPath = relative.substringBeforeLast('/', "")
                var parent = DocumentsContract.buildDocumentUriUsingTree(tree, rootId)
                if (parentPath.isNotEmpty()) {
                    for (part in parentPath.split('/')) {
                        val existing = listChildren(context, tree, parent)
                            .firstOrNull { it.directory && it.name == part }
                        parent = existing?.uri ?: DocumentsContract.createDocument(
                            context.contentResolver, parent,
                            DocumentsContract.Document.MIME_TYPE_DIR, part
                        ) ?: throw IOException("Cannot create workspace directory $part")
                    }
                }
                val leaf = file.name
                val existing = listChildren(context, tree, parent).firstOrNull { it.name == leaf }
                if (existing != null) context.contentResolver.delete(existing.uri, null, null)
                val destination = DocumentsContract.createDocument(
                    context.contentResolver,
                    parent,
                    mimeFor(leaf),
                    leaf
                ) ?: throw IOException("Cannot export $relative")
                context.contentResolver.openOutputStream(destination, "w")?.use { output ->
                    file.inputStream().use { it.copyTo(output) }
                } ?: throw IOException("Cannot export $relative")
                updated++
            }
        return updated
    }

    fun syncFile(context: Context, relativePath: String) {
        val tree = uri(context) ?: return
        val file = safeLocal(context, relativePath)
        if (!file.isFile) throw IOException("Workspace file is missing: $relativePath")
        val (parent, leaf) = parentDocument(context, tree, relativePath)
        val existing = listChildren(context, tree, parent).firstOrNull { it.name == leaf }
        val target = existing?.uri ?: DocumentsContract.createDocument(
            context.contentResolver, parent, mimeFor(leaf), leaf
        ) ?: throw IOException("Cannot create workspace file $relativePath")
        context.contentResolver.openOutputStream(target, "wt")?.use { output ->
            FileInputStream(file).use { it.copyTo(output) }
        } ?: throw IOException("Cannot export $relativePath")
    }

    fun syncDirectory(context: Context, relativePath: String) {
        val tree = uri(context) ?: return
        val segments = safeSegments(relativePath)
        var parent = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        for (segment in segments) {
            val existing = listChildren(context, tree, parent)
                .firstOrNull { it.directory && it.name == segment }
            parent = existing?.uri ?: DocumentsContract.createDocument(
                context.contentResolver, parent, DocumentsContract.Document.MIME_TYPE_DIR, segment
            ) ?: throw IOException("Cannot create workspace directory $segment")
        }
    }

    fun deleteDocument(context: Context, relativePath: String) {
        val tree = uri(context) ?: return
        val (parent, leaf) = parentDocument(context, tree, relativePath)
        listChildren(context, tree, parent).firstOrNull { it.name == leaf }?.let {
            if (context.contentResolver.delete(it.uri, null, null) == 0) {
                throw IOException("Cannot delete selected-workspace entry $relativePath")
            }
        }
    }

    /** Captures file signatures before a terminal command for bounded change syncing. */
    fun snapshot(context: Context): Map<String, String> {
        val root = root(context).canonicalFile
        return root.walkTopDown().maxDepth(MAX_DEPTH)
            .filter { (it.isFile || it.isDirectory && it != root) && isWithin(root, runCatching { it.canonicalFile }.getOrNull() ?: return@filter false) }
            .take(MAX_FILES + 1)
            .associate {
                it.relativeTo(root).invariantSeparatorsPath to
                    if (it.isDirectory) "dir" else "${it.length()}:${it.lastModified()}"
            }
    }

    fun syncChanged(context: Context, before: Map<String, String>) {
        val after = snapshot(context)
        val changed = after.filter { (path, signature) -> before[path] != signature }.keys
        val removed = before.keys - after.keys
        for ((path, signature) in after.filter { (path, signature) -> before[path] != signature }) {
            if (signature == "dir") {
                syncDirectory(context, path)
                continue
            }
            val parent = path.substringBeforeLast('/', "")
            if (parent.isNotEmpty()) syncDirectory(context, parent)
            syncFile(context, path)
        }
        for (path in removed.sortedByDescending { it.count { ch -> ch == '/' } }) {
            runCatching { deleteDocument(context, path) }
        }
    }

    private data class Node(val uri: Uri, val relative: String, val depth: Int)
    private data class Child(val uri: Uri, val name: String, val directory: Boolean)

    private fun listChildren(context: Context, tree: Uri, parent: Uri): List<Child> {
        val id = DocumentsContract.getDocumentId(parent)
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, id)
        val result = ArrayList<Child>()
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE
        )
        context.contentResolver.query(children, projection, null, null, null)?.use { cursor: Cursor ->
            val idCol = cursor.getColumnIndexOrThrow(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
            val nameCol = cursor.getColumnIndexOrThrow(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
            val mimeCol = cursor.getColumnIndexOrThrow(DocumentsContract.Document.COLUMN_MIME_TYPE)
            while (cursor.moveToNext()) {
                val childId = cursor.getString(idCol)
                val mime = cursor.getString(mimeCol)
                result.add(
                    Child(
                        DocumentsContract.buildDocumentUriUsingTree(tree, childId),
                        cursor.getString(nameCol).orEmpty(),
                        mime == DocumentsContract.Document.MIME_TYPE_DIR
                    )
                )
            }
        }
        return result
    }

    private fun parentDocument(context: Context, tree: Uri, relativePath: String): Pair<Uri, String> {
        val segments = safeSegments(relativePath)
        if (segments.isEmpty()) throw IOException("Workspace root is not a file")
        var parent = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        for (segment in segments.dropLast(1)) {
            val existing = listChildren(context, tree, parent)
                .firstOrNull { it.directory && it.name == segment }
            parent = existing?.uri ?: throw IOException("Selected workspace directory is missing: $segment")
        }
        return parent to segments.last()
    }

    private fun safeLocal(context: Context, relativePath: String): File {
        val root = root(context).canonicalFile
        val target = File(root, relativePath).canonicalFile
        if (!isWithin(root, target)) throw IOException("Path is outside workspace")
        return target
    }

    private fun safeSegments(value: String): List<String> {
        val segments = value.replace('\\', '/').split('/').filter { it.isNotEmpty() }
        if (segments.any { it == "." || it == ".." || safeName(it) != it }) {
            throw IOException("Unsafe workspace path")
        }
        return segments
    }

    private fun isWithin(root: File, file: File): Boolean =
        file.path == root.path || file.path.startsWith(root.path + File.separator)

    private fun safeName(name: String): String {
        if (name.isBlank() || name == "." || name == ".." || name.contains('/') || name.contains('\\')) {
            throw IOException("Unsafe workspace entry name")
        }
        return name.take(240)
    }

    private fun mimeFor(name: String): String = when (name.substringAfterLast('.', "").lowercase()) {
        "kt", "java", "js", "ts", "py", "sh", "md", "txt", "xml", "json", "html", "css" -> "text/plain"
        else -> "application/octet-stream"
    }
}
