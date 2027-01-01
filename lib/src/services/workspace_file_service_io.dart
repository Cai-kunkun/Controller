import 'dart:convert';
import 'dart:io';

import 'workspace_file_api.dart';

const int _maxWorkspaceTextBytes = 1024 * 1024;
const int _maxReadableLines = 200;
const int _maxReadChars = 48 * 1024;
const int _maxSearchFileBytes = 512 * 1024;
const int _maxSearchFiles = 600;

const Set<String> _skippedDirectories = <String>{
  '.git',
  '.dart_tool',
  '.idea',
  '.gradle',
  '.next',
  '.venv',
  'build',
  'dist',
  'node_modules',
  'out',
  'target',
  'venv',
  '__pycache__',
};

/// 基于 `dart:io` 的本地工作区文件服务。
class IoWorkspaceFileService implements WorkspaceFileService {
  const IoWorkspaceFileService();

  @override
  Future<WorkspaceListResult> listTree(
    String rootPath, {
    String relativePath = '.',
    int maxDepth = 2,
    int maxEntries = 400,
  }) async {
    final String root = _realRoot(rootPath);
    final String rel = normalizeWorkspaceRelativePath(
      relativePath,
      allowRoot: true,
    );
    final String target = _resolveSafe(root, rel, allowRoot: true);
    final Directory dir = Directory(target);
    if (!dir.existsSync()) {
      throw WorkspaceFileException('目录不存在：$rel');
    }
    final int depthLimit = maxDepth.clamp(1, 4);
    final int entryLimit = maxEntries.clamp(1, 1000);
    final List<WorkspaceEntry> entries = <WorkspaceEntry>[];
    bool truncated = false;
    void walk(Directory current, String base, int depth) {
      if (truncated) return;
      List<FileSystemEntity> children;
      try {
        children = current.listSync(followLinks: false);
      } catch (_) {
        return;
      }
      children.sort((FileSystemEntity a, FileSystemEntity b) {
        final bool ad = a is Directory;
        final bool bd = b is Directory;
        if (ad != bd) return ad ? -1 : 1;
        return _basename(a.path)
            .toLowerCase()
            .compareTo(_basename(b.path).toLowerCase());
      });
      for (final FileSystemEntity entity in children) {
        if (truncated) return;
        final String name = _basename(entity.path);
        if (name == '.git' || name == '.DS_Store') continue;
        final bool isDir = entity is Directory;
        if (entity is! Directory && entity is! File) continue;
        if (isDir && _skippedDirectories.contains(name)) continue;
        if (entries.length >= entryLimit) {
          truncated = true;
          return;
        }
        final String childRel = base == '.' ? name : '$base/$name';
        int size = 0;
        if (!isDir) {
          try {
            size = (entity as File).statSync().size;
          } catch (_) {
            size = 0;
          }
        }
        entries.add(
          WorkspaceEntry(
            path: childRel,
            name: name,
            isDirectory: isDir,
            depth: depth,
            size: size,
          ),
        );
        if (isDir && depth < depthLimit) {
          walk(entity, childRel, depth + 1);
        }
      }
    }

    walk(dir, rel, 1);
    return WorkspaceListResult(entries: entries, truncated: truncated);
  }

  @override
  Future<WorkspaceReadResult> readText(
    String rootPath,
    String relativePath, {
    int startLine = 1,
    int? endLine,
  }) async {
    final String root = _realRoot(rootPath);
    final String rel = normalizeWorkspaceRelativePath(relativePath);
    final String full = _resolveSafe(root, rel, allowRoot: false);
    final File file = File(full);
    if (!file.existsSync()) {
      throw WorkspaceFileException('文件不存在：$rel');
    }
    if (FileSystemEntity.typeSync(full, followLinks: true) !=
        FileSystemEntityType.file) {
      throw WorkspaceFileException('不是普通文件：$rel');
    }
    final int length = file.statSync().size;
    if (length > _maxWorkspaceTextBytes) {
      throw const WorkspaceFileException('文件超过 1 MB，无法读取为文本');
    }
    final String text = _decodeText(file.readAsBytesSync(), rel);
    final List<String> lines = const LineSplitter().convert(text);
    if (lines.isEmpty) {
      return WorkspaceReadResult(
        path: rel,
        content: '',
        startLine: 1,
        endLine: 0,
        totalLines: 0,
        truncated: false,
      );
    }
    final int total = lines.length;
    final int start = startLine < 1 ? 1 : startLine.clamp(1, total);
    final int limitEnd = (endLine ?? (start + _maxReadableLines - 1)).clamp(
      start,
      total,
    );
    final int allowedEnd = (start + _maxReadableLines - 1).clamp(start, total);
    int end = limitEnd < allowedEnd ? limitEnd : allowedEnd;
    final List<String> selected = <String>[];
    int chars = 0;
    bool tooLong = false;
    for (int i = start - 1; i < end; i++) {
      final String line = lines[i];
      if (chars > 0 && chars + line.length + 1 > _maxReadChars) {
        end = i;
        tooLong = true;
        break;
      }
      selected.add(line);
      chars += line.length + 1;
    }
    if (selected.isEmpty && end >= start) {
      // 单行本身超过字符预算时至少返回截断后的这一行。
      final String first = lines[start - 1];
      selected.add(
        first.length > _maxReadChars
            ? first.substring(0, _maxReadChars)
            : first,
      );
      end = start;
      tooLong = true;
    }
    return WorkspaceReadResult(
      path: rel,
      content: selected.join('\n'),
      startLine: start,
      endLine: end,
      totalLines: total,
      truncated: tooLong || end < total,
    );
  }

  @override
  Future<String> readWholeText(String rootPath, String relativePath) async {
    final String root = _realRoot(rootPath);
    final String rel = normalizeWorkspaceRelativePath(relativePath);
    final String full = _resolveSafe(root, rel, allowRoot: false);
    final File file = File(full);
    if (!file.existsSync()) {
      throw WorkspaceFileException('文件不存在：$rel');
    }
    if (FileSystemEntity.typeSync(full, followLinks: true) !=
        FileSystemEntityType.file) {
      throw WorkspaceFileException('不是普通文件：$rel');
    }
    if (file.statSync().size > _maxWorkspaceTextBytes) {
      throw const WorkspaceFileException('文件超过 1 MB，无法作为文本打开');
    }
    return _decodeText(file.readAsBytesSync(), rel);
  }

  @override
  Future<int> writeText(
    String rootPath,
    String relativePath,
    String content,
  ) async {
    final String root = _realRoot(rootPath);
    final String rel = normalizeWorkspaceRelativePath(relativePath);
    final List<int> bytes = utf8.encode(content);
    if (bytes.length > _maxWorkspaceTextBytes) {
      throw const WorkspaceFileException('写入内容超过 1 MB 限制');
    }
    final String full = _resolveSafe(root, rel, allowRoot: false);
    final File file = File(full);
    if (file.existsSync() && FileSystemEntity.isDirectorySync(full)) {
      throw WorkspaceFileException('目标路径是目录，不能写入文件：$rel');
    }
    final Directory parent = file.parent;
    if (!parent.existsSync()) {
      parent.createSync(recursive: true);
    }
    // 创建父目录后再次确认解析后的路径仍在工作区内。
    _resolveSafe(root, rel, allowRoot: false);
    file.writeAsBytesSync(bytes, flush: true);
    return bytes.length;
  }

  @override
  Future<int> editText(
    String rootPath,
    String relativePath, {
    required String oldString,
    required String newString,
    bool replaceAll = false,
  }) async {
    if (oldString.isEmpty) {
      throw const WorkspaceFileException('old_string 不能为空');
    }
    final String root = _realRoot(rootPath);
    final String rel = normalizeWorkspaceRelativePath(relativePath);
    final String full = _resolveSafe(root, rel, allowRoot: false);
    final File file = File(full);
    if (!file.existsSync()) {
      throw WorkspaceFileException('文件不存在：$rel');
    }
    if (file.statSync().size > _maxWorkspaceTextBytes) {
      throw const WorkspaceFileException('文件超过 1 MB，无法编辑');
    }
    final String text = _decodeText(file.readAsBytesSync(), rel);
    final int count = _countOccurrences(text, oldString);
    if (count == 0) {
      throw WorkspaceFileException('在 $rel 中没有找到 old_string 完全匹配的文本');
    }
    if (count > 1 && !replaceAll) {
      throw WorkspaceFileException(
        'old_string 在 $rel 中出现 $count 次，请提供更多上下文使其唯一，或设置 replace_all 为 true',
      );
    }
    if (oldString == newString) return 0;
    final String next = replaceAll
        ? text.replaceAll(oldString, newString)
        : text.replaceFirst(oldString, newString);
    final List<int> bytes = utf8.encode(next);
    if (bytes.length > _maxWorkspaceTextBytes) {
      throw const WorkspaceFileException('修改后的文件超过 1 MB 限制');
    }
    file.writeAsBytesSync(bytes, flush: true);
    return replaceAll ? count : 1;
  }

  @override
  Future<List<WorkspaceSearchMatch>> searchText(
    String rootPath,
    String query, {
    String relativePath = '.',
    String? glob,
    int maxMatches = 100,
  }) async {
    if (query.isEmpty) {
      throw const WorkspaceFileException('搜索关键词不能为空');
    }
    final String root = _realRoot(rootPath);
    final String rel = normalizeWorkspaceRelativePath(
      relativePath,
      allowRoot: true,
    );
    final String target = _resolveSafe(root, rel, allowRoot: true);
    final String lowerQuery = query.toLowerCase();
    final String? normalizedGlob = (glob == null || glob.trim().isEmpty)
        ? null
        : glob.trim().replaceAll('\\', '/');
    final int limit = maxMatches.clamp(1, 300);
    final List<WorkspaceSearchMatch> matches = <WorkspaceSearchMatch>[];
    int scannedFiles = 0;

    bool checkFile(File file, String relPath) {
      if (matches.length >= limit || scannedFiles >= _maxSearchFiles) {
        return false;
      }
      if (normalizedGlob != null && !_globMatches(normalizedGlob, relPath)) {
        return true;
      }
      try {
        if (file.statSync().size > _maxSearchFileBytes) return true;
        final String text = _decodeText(file.readAsBytesSync(), relPath);
        scannedFiles++;
        final List<String> lines = const LineSplitter().convert(text);
        for (int i = 0; i < lines.length; i++) {
          final String line = lines[i];
          if (line.toLowerCase().contains(lowerQuery)) {
            String snippet = line.trim();
            if (snippet.length > 240) {
              snippet = '${snippet.substring(0, 240)}…';
            }
            matches.add(
              WorkspaceSearchMatch(path: relPath, line: i + 1, text: snippet),
            );
            if (matches.length >= limit) return false;
          }
        }
      } catch (_) {
        // 跳过二进制、无法读取或非 UTF-8 文件。
      }
      return true;
    }

    if (FileSystemEntity.typeSync(target, followLinks: true) ==
        FileSystemEntityType.file) {
      checkFile(File(target), rel);
      return matches;
    }

    bool walk(Directory dir, String base) {
      List<FileSystemEntity> children;
      try {
        children = dir.listSync(followLinks: false);
      } catch (_) {
        return true;
      }
      children.sort(
        (FileSystemEntity a, FileSystemEntity b) =>
            a.path.toLowerCase().compareTo(b.path.toLowerCase()),
      );
      for (final FileSystemEntity entity in children) {
        if (matches.length >= limit || scannedFiles >= _maxSearchFiles) {
          return false;
        }
        final String name = _basename(entity.path);
        if (name == '.git' || name == '.DS_Store') continue;
        final String childRel = base == '.' ? name : '$base/$name';
        if (entity is Directory) {
          if (_skippedDirectories.contains(name)) continue;
          if (!walk(entity, childRel)) return false;
        } else if (entity is File) {
          if (!checkFile(entity, childRel)) return false;
        }
      }
      return true;
    }

    final Directory dir = Directory(target);
    if (!dir.existsSync()) {
      throw WorkspaceFileException('目录不存在：$rel');
    }
    walk(dir, rel);
    return matches;
  }

  String _realRoot(String rootPath) {
    final Directory dir = Directory(rootPath);
    if (!dir.existsSync()) {
      throw WorkspaceFileException('工作区文件夹不存在：$rootPath');
    }
    try {
      return dir.resolveSymbolicLinksSync();
    } catch (e) {
      throw WorkspaceFileException('无法访问工作区文件夹：$e');
    }
  }

  String _resolveSafe(
    String root,
    String relativePath, {
    required bool allowRoot,
  }) {
    final String rel = normalizeWorkspaceRelativePath(
      relativePath,
      allowRoot: allowRoot,
    );
    final String sep = Platform.pathSeparator;
    final List<String> segments = rel == '.' ? <String>[] : rel.split('/');
    String candidate = root;
    for (final String segment in segments) {
      candidate = candidate.endsWith(sep)
          ? '$candidate$segment'
          : '$candidate$sep$segment';
    }
    // 找到候选路径最深的已存在祖先并解析符号链接，防止通过链接跳出工作区。
    String existing = candidate;
    final List<String> rest = <String>[];
    while (true) {
      if (FileSystemEntity.typeSync(existing, followLinks: false) !=
          FileSystemEntityType.notFound) {
        break;
      }
      if (existing == root || existing.length <= root.length) break;
      final int index = existing.lastIndexOf(sep);
      if (index < 0 || index < root.length) break;
      rest.insert(0, existing.substring(index + 1));
      existing = existing.substring(0, index);
    }
    String resolvedExisting;
    try {
      final FileSystemEntityType type = FileSystemEntity.typeSync(
        existing,
        followLinks: true,
      );
      if (type == FileSystemEntityType.directory) {
        resolvedExisting = Directory(existing).resolveSymbolicLinksSync();
      } else if (type == FileSystemEntityType.file) {
        resolvedExisting = File(existing).resolveSymbolicLinksSync();
      } else {
        resolvedExisting = existing;
      }
    } catch (e) {
      throw WorkspaceFileException('路径无法解析：$e');
    }
    String resolvedTarget = resolvedExisting;
    for (final String part in rest) {
      resolvedTarget = resolvedTarget.endsWith(sep)
          ? '$resolvedTarget$part'
          : '$resolvedTarget$sep$part';
    }
    if (!_isWithin(root, resolvedTarget)) {
      throw const WorkspaceFileException('路径不能跳出工作区根目录');
    }
    return resolvedTarget;
  }

  bool _isWithin(String root, String target) {
    final String r = Platform.isWindows ? root.toLowerCase() : root;
    final String t = Platform.isWindows ? target.toLowerCase() : target;
    final String sep = Platform.pathSeparator;
    final String prefix = r.endsWith(sep) ? r : '$r$sep';
    return t == r || t.startsWith(prefix);
  }

  String _basename(String path) {
    final int index = path.lastIndexOf(Platform.pathSeparator);
    return index < 0 ? path : path.substring(index + 1);
  }

  String _decodeText(List<int> bytes, String name) {
    if (bytes.contains(0)) {
      throw WorkspaceFileException('$name：看起来是二进制文件，无法作为文本处理');
    }
    String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      throw WorkspaceFileException('$name：不是有效的 UTF-8 文本');
    }
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    if (text.isEmpty) return text;
    int control = 0;
    for (final int rune in text.runes) {
      if (rune < 0x20 && rune != 0x09 && rune != 0x0A && rune != 0x0D) {
        control++;
      }
    }
    if (control / text.runes.length > 0.02) {
      throw WorkspaceFileException('$name：看起来是二进制文件，无法作为文本处理');
    }
    return text;
  }

  int _countOccurrences(String text, String pattern) {
    int count = 0;
    int index = 0;
    while (true) {
      final int found = text.indexOf(pattern, index);
      if (found < 0) break;
      count++;
      index = found + pattern.length;
      if (pattern.isEmpty) break;
    }
    return count;
  }

  bool _globMatches(String pattern, String relPath) {
    final String target = pattern.contains('/')
        ? relPath
        : relPath.split('/').last;
    final StringBuffer regex = StringBuffer('^');
    int i = 0;
    while (i < pattern.length) {
      final String ch = pattern[i];
      if (ch == '*') {
        if (i + 1 < pattern.length && pattern[i + 1] == '*') {
          regex.write('.*');
          i += 2;
        } else {
          regex.write('[^/]*');
          i++;
        }
      } else if (ch == '?') {
        regex.write('[^/]');
        i++;
      } else {
        regex.write(RegExp.escape(ch));
        i++;
      }
    }
    regex.write(r'$');
    return RegExp(regex.toString(), caseSensitive: false).hasMatch(target);
  }
}

WorkspaceFileService createWorkspaceFileService() =>
    const IoWorkspaceFileService();
