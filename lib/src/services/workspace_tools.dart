import 'dart:convert';

import '../models/chat_models.dart';
import 'workspace_file_service.dart';

/// 模型可调用的工作区文件工具定义，遵循 OpenAI function calling 格式。
final List<LlmToolDefinition> workspaceToolDefinitions = <LlmToolDefinition>[
  const LlmToolDefinition(
    name: 'list_directory',
    description: '列出工作区内的目录树。path 为相对于工作区根目录的路径，默认列出根目录。',
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'path': <String, dynamic>{
          'type': 'string',
          'description': '相对工作区根目录的目录路径，例如 lib/src，默认为 .',
        },
        'max_depth': <String, dynamic>{
          'type': 'integer',
          'description': '递归深度，1 到 4，默认 2',
          'minimum': 1,
          'maximum': 4,
        },
      },
    },
  ),
  const LlmToolDefinition(
    name: 'read_file',
    description: '读取工作区内 UTF-8 文本文件的指定行区间，返回带行号的内容。修改文件前应先读取。',
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'path': <String, dynamic>{
          'type': 'string',
          'description': '相对工作区根目录的文件路径',
        },
        'start_line': <String, dynamic>{
          'type': 'integer',
          'description': '起始行号，从 1 开始，默认 1',
          'minimum': 1,
        },
        'end_line': <String, dynamic>{
          'type': 'integer',
          'description': '结束行号，省略时最多读取 200 行',
          'minimum': 1,
        },
      },
      'required': <String>['path'],
    },
  ),
  const LlmToolDefinition(
    name: 'write_file',
    description: '在工作区内创建或完整覆盖一个 UTF-8 文本文件，自动创建父目录。仅在需要新建文件或整体重写时使用。',
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'path': <String, dynamic>{
          'type': 'string',
          'description': '相对工作区根目录的文件路径',
        },
        'content': <String, dynamic>{
          'type': 'string',
          'description': '要写入的完整文件内容',
        },
      },
      'required': <String>['path', 'content'],
    },
  ),
  const LlmToolDefinition(
    name: 'edit_file',
    description: '精确编辑工作区内已有文件：把 old_string 替换为 new_string。old_string 必须与文件内容完全一致且通常应唯一。',
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'path': <String, dynamic>{
          'type': 'string',
          'description': '相对工作区根目录的文件路径',
        },
        'old_string': <String, dynamic>{
          'type': 'string',
          'description': '要被替换的原始文本，需与文件中的内容完全一致',
        },
        'new_string': <String, dynamic>{
          'type': 'string',
          'description': '替换后的新文本',
        },
        'replace_all': <String, dynamic>{
          'type': 'boolean',
          'description': '是否替换所有匹配项，默认 false 只允许唯一匹配',
        },
      },
      'required': <String>['path', 'old_string', 'new_string'],
    },
  ),
  const LlmToolDefinition(
    name: 'search_files',
    description: '在工作区文本文件中按子串搜索关键词，返回文件路径、行号与匹配行内容。',
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'query': <String, dynamic>{
          'type': 'string',
          'description': '要搜索的文本，不区分大小写',
        },
        'path': <String, dynamic>{
          'type': 'string',
          'description': '要搜索的子目录或文件，默认 .',
        },
        'glob': <String, dynamic>{
          'type': 'string',
          'description': '可选的文件名通配符，例如 *.dart 或 **/*.md',
        },
      },
      'required': <String>['query'],
    },
  ),
];

/// 写给模型的临时系统提示，引导其使用工作区文件工具。
String workspaceSystemPrompt(String rootPath) {
  return '你是一个可以操作本地工作区文件的编程助手。'
      '当前工作区根目录：$rootPath。'
      '需要查看目录或文件时使用 list_directory、read_file、search_files；'
      '需要新建或整体重写文件时使用 write_file；'
      '需要局部修改已有文件时使用 edit_file，修改前先读取相关文件。'
      '所有文件路径必须相对于工作区根目录，不能使用绝对路径或 ..。'
      '使用工具完成任务后，用简洁的中文总结你查看或修改了哪些文件。';
}

class WorkspaceToolResult {
  const WorkspaceToolResult({required this.output, required this.isError});

  final String output;
  final bool isError;
}

/// 在指定工作区根目录内执行模型发起的文件工具调用。
class WorkspaceToolExecutor {
  WorkspaceToolExecutor({
    required this.rootPath,
    WorkspaceFileService? fileService,
  }) : fileService = fileService ?? createWorkspaceFileService();

  final String rootPath;
  final WorkspaceFileService fileService;

  Future<WorkspaceToolResult> execute(LlmToolCall call) async {
    try {
      final Map<String, dynamic> args = _parseArguments(call.arguments);
      switch (call.name) {
        case 'list_directory':
          return WorkspaceToolResult(
            output: await _listDirectory(args),
            isError: false,
          );
        case 'read_file':
          return WorkspaceToolResult(
            output: await _readFile(args),
            isError: false,
          );
        case 'write_file':
          return WorkspaceToolResult(
            output: await _writeFile(args),
            isError: false,
          );
        case 'edit_file':
          return WorkspaceToolResult(
            output: await _editFile(args),
            isError: false,
          );
        case 'search_files':
          return WorkspaceToolResult(
            output: await _searchFiles(args),
            isError: false,
          );
        default:
          return WorkspaceToolResult(
            output: '未知工具：${call.name}',
            isError: true,
          );
      }
    } on WorkspaceFileException catch (e) {
      return WorkspaceToolResult(output: '错误：${e.message}', isError: true);
    } catch (e) {
      return WorkspaceToolResult(output: '错误：$e', isError: true);
    }
  }

  Future<String> _listDirectory(Map<String, dynamic> args) async {
    final String path = _stringArg(args, 'path', defaultValue: '.');
    final int maxDepth = _intArg(
      args,
      'max_depth',
      defaultValue: 2,
    ).clamp(1, 4);
    final WorkspaceListResult result = await fileService.listTree(
      rootPath,
      relativePath: path,
      maxDepth: maxDepth,
    );
    final String normalized = normalizeWorkspaceRelativePath(
      path,
      allowRoot: true,
    );
    final StringBuffer out = StringBuffer('目录：$normalized\n');
    if (result.entries.isEmpty) {
      out.write('（空目录）');
      return out.toString();
    }
    for (final WorkspaceEntry entry in result.entries) {
      final String indent = '  ' * (entry.depth - 1).clamp(0, 8);
      if (entry.isDirectory) {
        out.writeln('$indent[D] ${entry.path}/');
      } else {
        out.writeln('$indent[F] ${entry.path} (${entry.size} B)');
      }
    }
    if (result.truncated) {
      out.write('（条目过多，已截断）');
    }
    return _clip(out.toString());
  }

  Future<String> _readFile(Map<String, dynamic> args) async {
    final String path = _requiredString(args, 'path');
    final int startLine = _intArg(args, 'start_line', defaultValue: 1);
    final int? endLine = _optionalInt(args, 'end_line');
    final WorkspaceReadResult result = await fileService.readText(
      rootPath,
      path,
      startLine: startLine,
      endLine: endLine,
    );
    final StringBuffer out = StringBuffer('文件：${result.path}\n');
    if (result.totalLines == 0) {
      out.write('（空文件）');
      return out.toString();
    }
    out.writeln(
      '共 ${result.totalLines} 行，显示第 ${result.startLine}-${result.endLine} 行：',
    );
    final List<String> lines = result.content.split('\n');
    for (int i = 0; i < lines.length; i++) {
      final int lineNo = result.startLine + i;
      out.writeln('${lineNo.toString().padLeft(4)} | ${lines[i]}');
    }
    if (result.truncated) {
      out.writeln('…（内容已截断，可指定 start_line/end_line 继续读取）');
    }
    return _clip(out.toString());
  }

  Future<String> _writeFile(Map<String, dynamic> args) async {
    final String path = _requiredString(args, 'path');
    final Object? raw = args['content'];
    if (raw is! String) {
      throw const WorkspaceFileException('缺少字符串参数 content');
    }
    final int bytes = await fileService.writeText(rootPath, path, raw);
    final String normalized = normalizeWorkspaceRelativePath(path);
    return '已写入 $normalized（$bytes 字节）';
  }

  Future<String> _editFile(Map<String, dynamic> args) async {
    final String path = _requiredString(args, 'path');
    final Object? oldRaw = args['old_string'];
    final Object? newRaw = args['new_string'];
    if (oldRaw is! String || newRaw is! String) {
      throw const WorkspaceFileException('缺少字符串参数 old_string 或 new_string');
    }
    final bool replaceAll = args['replace_all'] == true;
    final int count = await fileService.editText(
      rootPath,
      path,
      oldString: oldRaw,
      newString: newRaw,
      replaceAll: replaceAll,
    );
    final String normalized = normalizeWorkspaceRelativePath(path);
    if (count == 0) return '未修改 $normalized（old_string 与 new_string 相同）';
    return '已编辑 $normalized，替换 $count 处';
  }

  Future<String> _searchFiles(Map<String, dynamic> args) async {
    final String query = _requiredString(args, 'query');
    final String path = _stringArg(args, 'path', defaultValue: '.');
    final String? glob = _optionalString(args, 'glob');
    final List<WorkspaceSearchMatch> matches = await fileService.searchText(
      rootPath,
      query,
      relativePath: path,
      glob: glob,
    );
    if (matches.isEmpty) return '未找到匹配项';
    final StringBuffer out = StringBuffer('找到 ${matches.length} 处匹配：\n');
    for (final WorkspaceSearchMatch m in matches) {
      out.writeln('${m.path}:${m.line}: ${m.text}');
    }
    return _clip(out.toString());
  }

  Map<String, dynamic> _parseArguments(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) return <String, dynamic>{};
    dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      throw const WorkspaceFileException('工具参数不是有效的 JSON');
    }
    if (decoded is! Map) {
      throw const WorkspaceFileException('工具参数必须是 JSON 对象');
    }
    return Map<String, dynamic>.from(decoded);
  }

  String _requiredString(Map<String, dynamic> args, String key) {
    final Object? value = args[key];
    if (value is! String || value.trim().isEmpty) {
      throw WorkspaceFileException('缺少字符串参数 $key');
    }
    return value;
  }

  String? _optionalString(Map<String, dynamic> args, String key) {
    final Object? value = args[key];
    if (value == null) return null;
    if (value is! String) {
      throw WorkspaceFileException('参数 $key 必须是字符串');
    }
    return value;
  }

  String _stringArg(
    Map<String, dynamic> args,
    String key, {
    required String defaultValue,
  }) {
    final Object? value = args[key];
    if (value == null) return defaultValue;
    if (value is! String) {
      throw WorkspaceFileException('参数 $key 必须是字符串');
    }
    return value;
  }

  int _intArg(
    Map<String, dynamic> args,
    String key, {
    required int defaultValue,
  }) {
    final Object? value = args[key];
    if (value == null) return defaultValue;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) {
      final int? parsed = int.tryParse(value);
      if (parsed != null) return parsed;
    }
    throw WorkspaceFileException('参数 $key 必须是整数');
  }

  int? _optionalInt(Map<String, dynamic> args, String key) {
    final Object? value = args[key];
    if (value == null) return null;
    return _intArg(args, key, defaultValue: 0);
  }

  String _clip(String out) {
    const int max = 32000;
    if (out.length <= max) return out;
    return '${out.substring(0, max)}\n…（输出过长，已截断）';
  }
}

/// 工具名称对应的中文展示名。
String toolDisplayName(String name) {
  switch (name) {
    case 'list_directory':
      return '查看目录';
    case 'read_file':
      return '读取文件';
    case 'write_file':
      return '写入文件';
    case 'edit_file':
      return '编辑文件';
    case 'search_files':
      return '搜索文件';
    default:
      return name;
  }
}

/// 从工具参数中提取用于卡片副标题的简短目标描述。
String toolTargetSummary(String name, String arguments) {
  try {
    final dynamic decoded = jsonDecode(arguments.trim());
    if (decoded is! Map) return '';
    final Map<dynamic, dynamic> args = decoded;
    switch (name) {
      case 'search_files':
        final String query = (args['query'] as String?)?.trim() ?? '';
        final String path = (args['path'] as String?)?.trim() ?? '';
        if (query.isNotEmpty && path.isNotEmpty && path != '.') {
          return '$query · $path';
        }
        return query;
      case 'list_directory':
        return (args['path'] as String?)?.trim() ?? '.';
      default:
        return (args['path'] as String?)?.trim() ?? '';
    }
  } catch (_) {
    return '';
  }
}
