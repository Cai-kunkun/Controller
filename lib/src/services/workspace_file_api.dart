/// 工作区文件操作中面向用户或模型的错误。
class WorkspaceFileException implements Exception {
  const WorkspaceFileException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 工作区文件树中的一个条目。
class WorkspaceEntry {
  const WorkspaceEntry({
    required this.path,
    required this.name,
    required this.isDirectory,
    required this.depth,
    this.size = 0,
  });

  /// 相对于工作区根目录的路径，统一使用 `/`。
  final String path;
  final String name;
  final bool isDirectory;
  final int depth;
  final int size;
}

class WorkspaceListResult {
  const WorkspaceListResult({required this.entries, required this.truncated});

  final List<WorkspaceEntry> entries;
  final bool truncated;
}

/// 读取文本文件某一区间的结果。
class WorkspaceReadResult {
  const WorkspaceReadResult({
    required this.path,
    required this.content,
    required this.startLine,
    required this.endLine,
    required this.totalLines,
    required this.truncated,
  });

  final String path;

  /// 选中区间内的原始文本，不含行号。
  final String content;
  final int startLine;
  final int endLine;
  final int totalLines;
  final bool truncated;
}

class WorkspaceSearchMatch {
  const WorkspaceSearchMatch({
    required this.path,
    required this.line,
    required this.text,
  });

  final String path;
  final int line;
  final String text;
}

/// 工作区文件读写抽象，便于测试与跨平台替换实现。
abstract class WorkspaceFileService {
  /// 递归列出目录树；`relativePath` 为空或 `.` 时从工作区根目录开始。
  Future<WorkspaceListResult> listTree(
    String rootPath, {
    String relativePath = '.',
    int maxDepth = 2,
    int maxEntries = 400,
  });

  /// 读取文本文件的指定行区间；不传 `endLine` 时最多读取 200 行。
  Future<WorkspaceReadResult> readText(
    String rootPath,
    String relativePath, {
    int startLine = 1,
    int? endLine,
  });

  /// 读取完整 UTF-8 文本文件（不超过 1 MB），供文件编辑器使用。
  Future<String> readWholeText(String rootPath, String relativePath);

  /// 创建或覆盖 UTF-8 文本文件，必要时自动创建父目录；返回写入字节数。
  Future<int> writeText(String rootPath, String relativePath, String content);

  /// 在文件中精确替换文本；`oldString` 必须唯一匹配，除非 `replaceAll` 为真。
  Future<int> editText(
    String rootPath,
    String relativePath, {
    required String oldString,
    required String newString,
    bool replaceAll = false,
  });

  /// 在工作区内按文本子串搜索，返回匹配行。
  Future<List<WorkspaceSearchMatch>> searchText(
    String rootPath,
    String query, {
    String relativePath = '.',
    String? glob,
    int maxMatches = 100,
  });
}

/// 把用户或模型传入的路径规范化为相对工作区根目录的 `/` 分隔路径。
///
/// 绝对路径、盘符路径与包含 `..` 的路径都会被拒绝，防止越出工作区。
String normalizeWorkspaceRelativePath(String input, {bool allowRoot = false}) {
  String value = input.trim().replaceAll('\\', '/');
  if (value.isEmpty) value = '.';
  if (value.contains('\u0000')) {
    throw const WorkspaceFileException('路径包含非法字符');
  }
  if (value.startsWith('/') || RegExp(r'^[A-Za-z]:').hasMatch(value)) {
    throw const WorkspaceFileException('请使用相对于工作区根目录的路径，不能使用绝对路径');
  }
  if (value.contains(':')) {
    throw const WorkspaceFileException('路径不能包含冒号');
  }
  final List<String> segments = <String>[];
  for (final String part in value.split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      throw const WorkspaceFileException('路径不能跳出工作区根目录');
    }
    segments.add(part);
  }
  if (segments.isEmpty) {
    if (allowRoot) return '.';
    throw const WorkspaceFileException('路径不能为空');
  }
  return segments.join('/');
}
