import 'dart:async';

import 'package:llm_chat_flutter/src/models/chat_models.dart';
import 'package:llm_chat_flutter/src/models/settings.dart';
import 'package:llm_chat_flutter/src/models/workspace_models.dart';
import 'package:llm_chat_flutter/src/services/llm_client.dart';
import 'package:llm_chat_flutter/src/services/file_service.dart';
import 'package:llm_chat_flutter/src/services/settings_store.dart';
import 'package:llm_chat_flutter/src/services/workspace_store.dart';
import 'package:llm_chat_flutter/src/services/workspace_file_service.dart';

/// 内存配置存储，记录保存次数与最后一次保存内容。
class MemorySettingsStore implements SettingsStore {
  MemorySettingsStore([Settings? initial])
    : saved = initial ?? Settings.defaults;

  Settings saved;
  int saveCount = 0;

  @override
  Future<Settings> load() async => saved;

  @override
  Future<void> save(Settings settings) async {
    saved = settings;
    saveCount++;
  }
}

class LlmCall {
  LlmCall(
    this.settings,
    this.messages, {
    this.tools = const <LlmToolDefinition>[],
    this.systemPrompt,
  });

  final Settings settings;
  final List<ChatTurn> messages;
  final List<LlmToolDefinition> tools;
  final String? systemPrompt;
}

/// 可手动推送事件的假客户端，用于控制器与界面测试。
class FakeLlmClient implements LlmClient {
  final List<LlmCall> calls = <LlmCall>[];
  StreamController<LlmEvent>? _controller;
  bool syncThrow = false;
  bool closed = false;

  @override
  Stream<LlmEvent> streamChat({
    required Settings settings,
    required List<ChatTurn> messages,
    List<LlmToolDefinition> tools = const <LlmToolDefinition>[],
    String? systemPrompt,
  }) {
    calls.add(
      LlmCall(
        settings,
        List<ChatTurn>.of(messages),
        tools: List<LlmToolDefinition>.of(tools),
        systemPrompt: systemPrompt,
      ),
    );
    if (syncThrow) throw const LlmException('boom');
    _controller = StreamController<LlmEvent>(sync: true);
    return _controller!.stream;
  }

  StreamController<LlmEvent> get controller => _controller!;

  void add(LlmEvent event) => controller.add(event);

  void addError(Object error) => controller.addError(error);

  Future<void> finish() async {
    final StreamController<LlmEvent>? c = _controller;
    if (c != null && !c.isClosed) await c.close();
  }

  @override
  void close() {
    closed = true;
    final StreamController<LlmEvent>? c = _controller;
    if (c != null && !c.isClosed) c.close();
  }
}

/// 内存工作区存储，用于测试会话切换与持久化。
class MemoryWorkspaceStore implements WorkspaceStore {
  MemoryWorkspaceStore([this.saved]);

  WorkspaceState? saved;
  int saveCount = 0;

  @override
  Future<WorkspaceState?> load() async => saved;

  @override
  Future<void> save(WorkspaceState state) async {
    saved = WorkspaceState(
      workspaces: List<Workspace>.of(state.workspaces),
      activeWorkspaceId: state.activeWorkspaceId,
      activeChatId: state.activeChatId,
    );
    saveCount++;
  }
}

class SavedFileCall {
  SavedFileCall({
    required this.existingPath,
    required this.suggestedName,
    required this.content,
    required this.saveAs,
  });

  final String? existingPath;
  final String suggestedName;
  final String content;
  final bool saveAs;
}

/// 可控的文件服务假实现，用于文件页、附件与导出测试。
class FakeFileService implements FileService {
  OpenTextFilesResult nextOpen = const OpenTextFilesResult(
    files: <TextFileData>[],
    errors: <String>[],
  );
  String? nextDirectory;
  bool throwOnPick = false;
  bool cancelSave = false;
  final List<SavedFileCall> saveCalls = <SavedFileCall>[];

  @override
  Future<String?> pickDirectory() async => nextDirectory;

  @override
  Future<OpenTextFilesResult> pickTextFiles() async {
    if (throwOnPick) {
      throw const FileOperationException('无法打开文件选择器');
    }
    return nextOpen;
  }

  @override
  Future<SavedTextFile?> saveText({
    String? existingPath,
    required String suggestedName,
    required String content,
    bool saveAs = false,
  }) async {
    saveCalls.add(
      SavedFileCall(
        existingPath: existingPath,
        suggestedName: suggestedName,
        content: content,
        saveAs: saveAs,
      ),
    );
    if (cancelSave) return null;
    String name = suggestedName.split(RegExp(r'[/\\]')).last;
    if (!name.contains('.')) name = '$name.txt';
    return SavedTextFile(name: name, path: existingPath ?? 'C:/fake/$name');
  }
}

/// 内存工作区文件服务，用于界面测试中的工具调用展示。
class FakeWorkspaceFileService implements WorkspaceFileService {
  List<WorkspaceEntry> entries = const <WorkspaceEntry>[
    WorkspaceEntry(
      path: 'README.md',
      name: 'README.md',
      isDirectory: false,
      depth: 1,
      size: 15,
    ),
  ];
  String readContent = 'hello workspace';
  final List<String> writtenPaths = <String>[];

  @override
  Future<WorkspaceListResult> listTree(
    String rootPath, {
    String relativePath = '.',
    int maxDepth = 2,
    int maxEntries = 400,
  }) async {
    return WorkspaceListResult(entries: entries, truncated: false);
  }

  @override
  Future<WorkspaceReadResult> readText(
    String rootPath,
    String relativePath, {
    int startLine = 1,
    int? endLine,
  }) async {
    final List<String> lines = readContent.split('\n');
    final int total = lines.length;
    final int start = startLine.clamp(1, total);
    final int end = (endLine ?? total).clamp(start, total);
    return WorkspaceReadResult(
      path: relativePath,
      content: lines.sublist(start - 1, end).join('\n'),
      startLine: start,
      endLine: end,
      totalLines: total,
      truncated: end < total,
    );
  }

  @override
  Future<String> readWholeText(String rootPath, String relativePath) async {
    return readContent;
  }

  @override
  Future<int> writeText(
    String rootPath,
    String relativePath,
    String content,
  ) async {
    writtenPaths.add(relativePath);
    return content.length;
  }

  @override
  Future<int> editText(
    String rootPath,
    String relativePath, {
    required String oldString,
    required String newString,
    bool replaceAll = false,
  }) async {
    return 1;
  }

  @override
  Future<List<WorkspaceSearchMatch>> searchText(
    String rootPath,
    String query, {
    String relativePath = '.',
    String? glob,
    int maxMatches = 100,
  }) async {
    return const <WorkspaceSearchMatch>[];
  }
}
