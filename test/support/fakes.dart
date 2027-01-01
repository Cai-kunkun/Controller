import 'dart:async';

import 'package:llm_chat_flutter/src/models/chat_models.dart';
import 'package:llm_chat_flutter/src/models/settings.dart';
import 'package:llm_chat_flutter/src/services/llm_client.dart';
import 'package:llm_chat_flutter/src/services/file_service.dart';
import 'package:llm_chat_flutter/src/services/settings_store.dart';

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
  LlmCall(this.settings, this.messages);

  final Settings settings;
  final List<ChatTurn> messages;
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
  }) {
    calls.add(LlmCall(settings, List<ChatTurn>.of(messages)));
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
  bool throwOnPick = false;
  bool cancelSave = false;
  final List<SavedFileCall> saveCalls = <SavedFileCall>[];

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
