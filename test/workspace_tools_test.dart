import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:llm_chat_flutter/src/models/chat_models.dart';
import 'package:llm_chat_flutter/src/services/workspace_file_service_io.dart';
import 'package:llm_chat_flutter/src/services/workspace_tools.dart';

void main() {
  late Directory temp;
  late WorkspaceToolExecutor executor;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('controller_tools_test_');
    executor = WorkspaceToolExecutor(
      rootPath: temp.path,
      fileService: const IoWorkspaceFileService(),
    );
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  Future<WorkspaceToolResult> call(String name, Map<String, dynamic> args) {
    return executor.execute(
      LlmToolCall(id: 'call_1', name: name, arguments: jsonEncode(args)),
    );
  }

  test('tool definitions expose the five workspace file tools', () {
    expect(
      workspaceToolDefinitions.map((LlmToolDefinition d) => d.name).toList(),
      <String>[
        'list_directory',
        'read_file',
        'write_file',
        'edit_file',
        'search_files',
      ],
    );
    expect(workspaceSystemPrompt(temp.path), contains(temp.path));
  });

  test(
    'write, read, edit, list and search tools operate on the workspace',
    () async {
      final WorkspaceToolResult write = await call(
        'write_file',
        <String, dynamic>{
          'path': 'lib/main.dart',
          'content': 'void main() {\n  print("old");\n}\n',
        },
      );
      expect(write.isError, isFalse);
      expect(write.output, contains('已写入 lib/main.dart'));
      expect(File('${temp.path}/lib/main.dart').existsSync(), isTrue);

      final WorkspaceToolResult read = await call(
        'read_file',
        <String, dynamic>{
          'path': 'lib/main.dart',
          'start_line': 2,
          'end_line': 2,
        },
      );
      expect(read.isError, isFalse);
      expect(read.output, contains('2 |   print("old");'));
      expect(read.output, contains('共 3 行'));

      final WorkspaceToolResult edit = await call(
        'edit_file',
        <String, dynamic>{
          'path': 'lib/main.dart',
          'old_string': 'print("old")',
          'new_string': 'print("new")',
        },
      );
      expect(edit.isError, isFalse);
      expect(edit.output, contains('替换 1 处'));
      expect(
        File('${temp.path}/lib/main.dart').readAsStringSync(),
        contains('print("new")'),
      );

      final WorkspaceToolResult list = await call(
        'list_directory',
        <String, dynamic>{'path': '.', 'max_depth': 2},
      );
      expect(list.isError, isFalse);
      expect(list.output, contains('[D] lib/'));
      expect(list.output, contains('[F] lib/main.dart'));

      final WorkspaceToolResult search = await call(
        'search_files',
        <String, dynamic>{'query': 'new', 'path': 'lib', 'glob': '*.dart'},
      );
      expect(search.isError, isFalse);
      expect(search.output, contains('lib/main.dart:2'));
    },
  );

  test('tool errors are returned as readable error results', () async {
    final WorkspaceToolResult missing = await call(
      'read_file',
      <String, dynamic>{'path': '../secret.txt'},
    );
    expect(missing.isError, isTrue);
    expect(missing.output, contains('跳出工作区'));

    final WorkspaceToolResult badArgs = await call(
      'write_file',
      <String, dynamic>{'path': 'note.txt'},
    );
    expect(badArgs.isError, isTrue);
    expect(badArgs.output, contains('content'));

    final WorkspaceToolResult unknown = await call(
      'run_shell',
      <String, dynamic>{'cmd': 'dir'},
    );
    expect(unknown.isError, isTrue);
    expect(unknown.output, contains('未知工具'));

    final WorkspaceToolResult badJson = await executor.execute(
      const LlmToolCall(id: 'bad', name: 'read_file', arguments: 'not-json'),
    );
    expect(badJson.isError, isTrue);
    expect(badJson.output, contains('JSON'));
  });

  test('tool display helpers describe names and targets', () {
    expect(toolDisplayName('read_file'), '读取文件');
    expect(toolDisplayName('unknown'), 'unknown');
    expect(
      toolTargetSummary(
        'edit_file',
        jsonEncode(<String, String>{'path': 'lib/main.dart'}),
      ),
      'lib/main.dart',
    );
    expect(
      toolTargetSummary(
        'search_files',
        jsonEncode(<String, String>{'query': 'foo', 'path': 'lib'}),
      ),
      'foo · lib',
    );
    expect(toolTargetSummary('read_file', 'bad json'), '');
  });
}
