import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../models/chat_models.dart';
import '../models/settings.dart';
import '../models/workspace_models.dart';
import '../services/endpoint.dart';
import '../services/llm_client.dart';
import '../services/settings_store.dart';
import '../services/workspace_file_service.dart';
import '../services/workspace_store.dart';
import '../services/workspace_tools.dart';

/// 一次发送请求的最终结果，供界面决定是否回填输入框。
enum SendOutcome {
  completed,
  stopped,
  failedNoOutput,
  failedWithOutput,
  validationFailed,
}

enum ChatStatusKind { idle, busy, stopped, error }

/// 聊天状态控制器：管理聊天消息、多轮历史、工作区/会话、流式工具调用与配置保存。
class ChatController extends ChangeNotifier {
  ChatController({
    required LlmClient client,
    required SettingsStore store,
    required Settings settings,
    WorkspaceStore? workspaceStore,
    WorkspaceState? initialWorkspaceState,
    WorkspaceFileService? workspaceFileService,
  }) : _client = client,
       _store = store,
       _settings = settings,
       _workspaceStore = workspaceStore,
       _workspaceFileService =
           workspaceFileService ?? createWorkspaceFileService() {
    _initializeWorkspaces(initialWorkspaceState);
  }

  static const int _maxToolRounds = 12;

  final LlmClient _client;
  final SettingsStore _store;
  final WorkspaceStore? _workspaceStore;
  final WorkspaceFileService _workspaceFileService;

  Settings _settings;
  late final List<Workspace> _workspaces;
  String _activeWorkspaceId = '';
  String _activeChatId = '';
  late ChatSession _activeSession;
  late int _nextId;
  int _idCounter = 0;

  bool _busy = false;
  bool _cancelRequested = false;
  bool _executingTools = false;
  bool _runHadOutput = false;
  String _statusText = '就绪';
  ChatStatusKind _statusKind = ChatStatusKind.idle;
  StreamSubscription<LlmEvent>? _subscription;
  Completer<SendOutcome>? _sendCompleter;
  Timer? _saveDebounce;
  Timer? _workspaceSaveDebounce;
  List<LlmToolCall> _pendingToolCalls = const <LlmToolCall>[];
  int _toolRounds = 0;

  Settings get settings => _settings;
  List<ChatMessage> get messages =>
      UnmodifiableListView<ChatMessage>(_activeSession.messages);
  List<ChatTurn> get history =>
      UnmodifiableListView<ChatTurn>(_activeSession.turns);
  bool get busy => _busy;
  String get statusText => _statusText;
  ChatStatusKind get statusKind => _statusKind;

  List<Workspace> get workspaces =>
      UnmodifiableListView<Workspace>(_workspaces);
  String get activeWorkspaceId => _activeWorkspaceId;
  String get activeChatId => _activeChatId;
  Workspace get activeWorkspace {
    for (final Workspace w in _workspaces) {
      if (w.id == _activeWorkspaceId) return w;
    }
    return _workspaces.first;
  }

  ChatSession get activeChat => _activeSession;
  String? get activeWorkspaceRoot => activeWorkspace.rootPath;
  bool get canUseWorkspaceTools => activeWorkspace.hasRoot;

  void _initializeWorkspaces(WorkspaceState? initial) {
    final List<Workspace> list = initial?.workspaces ?? <Workspace>[];
    final List<Workspace> cleaned = <Workspace>[];
    for (final Workspace workspace in list) {
      if (workspace.id.trim().isEmpty) continue;
      cleaned.add(workspace);
    }
    if (cleaned.isEmpty) {
      cleaned.add(_createWorkspace(name: '默认工作区', rootPath: null));
    }
    for (final Workspace workspace in cleaned) {
      if (workspace.chats.isEmpty) {
        workspace.chats.add(_newSession());
      }
    }
    _workspaces = cleaned;
    Workspace? active;
    for (final Workspace workspace in _workspaces) {
      if (workspace.id == initial?.activeWorkspaceId) {
        active = workspace;
        break;
      }
    }
    active ??= _workspaces.first;
    ChatSession? chat;
    for (final ChatSession session in active.chats) {
      if (session.id == initial?.activeChatId) {
        chat = session;
        break;
      }
    }
    chat ??= active.chats.first;
    _activeWorkspaceId = active.id;
    _activeChatId = chat.id;
    _activeSession = chat;
    _nextId = _computeNextId();
  }

  int _computeNextId() {
    int maxId = 0;
    for (final Workspace workspace in _workspaces) {
      for (final ChatSession session in workspace.chats) {
        for (final ChatMessage message in session.messages) {
          if (message.id > maxId) maxId = message.id;
        }
      }
    }
    return maxId + 1;
  }

  String _newId(String prefix) {
    _idCounter++;
    return '${prefix}_${DateTime.now().microsecondsSinceEpoch}_$_idCounter';
  }

  ChatSession _newSession() {
    final DateTime now = DateTime.now();
    return ChatSession(
      id: _newId('c'),
      title: ChatSession.defaultTitle,
      createdAt: now,
      updatedAt: now,
    );
  }

  Workspace _createWorkspace({required String name, String? rootPath}) {
    final Workspace workspace = Workspace(
      id: _newId('w'),
      name: name,
      rootPath: rootPath,
      createdAt: DateTime.now(),
      chats: <ChatSession>[_newSession()],
    );
    return workspace;
  }

  Workspace? _findWorkspace(String id) {
    for (final Workspace workspace in _workspaces) {
      if (workspace.id == id) return workspace;
    }
    return null;
  }

  ChatSession? _findSession(Workspace workspace, String chatId) {
    for (final ChatSession session in workspace.chats) {
      if (session.id == chatId) return session;
    }
    return null;
  }

  void _touchSession() {
    _activeSession.updatedAt = DateTime.now();
    _scheduleWorkspaceSave();
  }

  /// 更新配置并做 450ms 防抖保存。
  void updateSettings({
    String? baseUrl,
    String? apiKey,
    String? model,
    ReasoningEffort? reasoningEffort,
    int? contextLength,
  }) {
    final Settings next = _settings.copyWith(
      baseUrl: baseUrl,
      apiKey: apiKey,
      model: model,
      reasoningEffort: reasoningEffort,
      contextLength: contextLength,
    );
    if (next == _settings) return;
    _settings = next;
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 450), () {
      unawaited(saveNow());
    });
  }

  /// 立即把当前配置写入存储；返回是否成功，失败不抛出异常打断界面。
  Future<bool> saveNow() async {
    _saveDebounce?.cancel();
    _saveDebounce = null;
    try {
      await _store.save(_settings);
      return true;
    } catch (_) {
      // 配置保存失败不影响聊天功能
      return false;
    }
  }

  void _scheduleWorkspaceSave() {
    if (_workspaceStore == null) return;
    _workspaceSaveDebounce?.cancel();
    _workspaceSaveDebounce = Timer(const Duration(milliseconds: 300), () {
      unawaited(saveWorkspacesNow());
    });
  }

  /// 立即把工作区与会话快照写入存储。
  Future<void> saveWorkspacesNow() async {
    final WorkspaceStore? store = _workspaceStore;
    if (store == null) return;
    _workspaceSaveDebounce?.cancel();
    _workspaceSaveDebounce = null;
    try {
      await store.save(
        WorkspaceState(
          workspaces: _workspaces,
          activeWorkspaceId: _activeWorkspaceId,
          activeChatId: _activeChatId,
        ),
      );
    } catch (_) {
      // 工作区持久化失败不影响聊天与文件工具继续运行
    }
  }

  /// 在当前或指定工作区下新建聊天并切换过去；生成回复期间返回 null。
  ChatSession? newChat({String? workspaceId}) {
    if (_busy) return null;
    final Workspace? workspace = workspaceId == null
        ? activeWorkspace
        : _findWorkspace(workspaceId);
    if (workspace == null) return null;
    final ChatSession session = _newSession();
    workspace.chats.insert(0, session);
    _activeWorkspaceId = workspace.id;
    _activeChatId = session.id;
    _activeSession = session;
    notifyListeners();
    unawaited(saveWorkspacesNow());
    return session;
  }

  /// 切换到指定工作区下的聊天会话。
  bool selectChat(String workspaceId, String chatId) {
    if (_busy) return false;
    final Workspace? workspace = _findWorkspace(workspaceId);
    if (workspace == null) return false;
    final ChatSession? session = _findSession(workspace, chatId);
    if (session == null) return false;
    if (_activeWorkspaceId == workspace.id && _activeChatId == session.id) {
      return true;
    }
    _activeWorkspaceId = workspace.id;
    _activeChatId = session.id;
    _activeSession = session;
    notifyListeners();
    unawaited(saveWorkspacesNow());
    return true;
  }

  /// 切换到指定工作区，并打开其中第一个聊天。
  bool selectWorkspace(String workspaceId) {
    if (_busy) return false;
    final Workspace? workspace = _findWorkspace(workspaceId);
    if (workspace == null) return false;
    if (workspace.chats.isEmpty) {
      workspace.chats.add(_newSession());
    }
    return selectChat(workspace.id, workspace.chats.first.id);
  }

  bool renameChat(String workspaceId, String chatId, String title) {
    final String trimmed = title.trim();
    if (trimmed.isEmpty) return false;
    final Workspace? workspace = _findWorkspace(workspaceId);
    if (workspace == null) return false;
    final ChatSession? session = _findSession(workspace, chatId);
    if (session == null) return false;
    session.title = trimmed;
    session.updatedAt = DateTime.now();
    notifyListeners();
    unawaited(saveWorkspacesNow());
    return true;
  }

  bool deleteChat(String workspaceId, String chatId) {
    if (_busy) return false;
    final Workspace? workspace = _findWorkspace(workspaceId);
    if (workspace == null) return false;
    final int index = workspace.chats.indexWhere(
      (ChatSession c) => c.id == chatId,
    );
    if (index < 0) return false;
    workspace.chats.removeAt(index);
    if (workspace.chats.isEmpty) {
      workspace.chats.add(_newSession());
    }
    if (workspace.id == _activeWorkspaceId && _activeChatId == chatId) {
      final ChatSession next = workspace.chats.first;
      _activeChatId = next.id;
      _activeSession = next;
    }
    notifyListeners();
    unawaited(saveWorkspacesNow());
    return true;
  }

  /// 新增工作区并切换到其中新建的聊天；文件夹已有工作区时返回 null。
  Workspace? addWorkspace({required String name, String? rootPath}) {
    if (_busy) return null;
    final String? trimmedRoot = rootPath == null || rootPath.trim().isEmpty
        ? null
        : rootPath.trim();
    if (trimmedRoot != null) {
      final String normalized = trimmedRoot.toLowerCase();
      for (final Workspace existing in _workspaces) {
        final String? path = existing.rootPath;
        if (path != null && path.trim().toLowerCase() == normalized) {
          return null;
        }
      }
    }
    String workspaceName = name.trim();
    if (workspaceName.isEmpty) {
      workspaceName = trimmedRoot == null ? '新工作区' : _basename(trimmedRoot);
    }
    final Workspace workspace = _createWorkspace(
      name: workspaceName,
      rootPath: trimmedRoot,
    );
    _workspaces.add(workspace);
    _activeWorkspaceId = workspace.id;
    _activeChatId = workspace.chats.first.id;
    _activeSession = workspace.chats.first;
    notifyListeners();
    unawaited(saveWorkspacesNow());
    return workspace;
  }

  bool renameWorkspace(String workspaceId, String name) {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) return false;
    final Workspace? workspace = _findWorkspace(workspaceId);
    if (workspace == null) return false;
    workspace.name = trimmed;
    notifyListeners();
    unawaited(saveWorkspacesNow());
    return true;
  }

  /// 删除工作区及其聊天记录，不删除磁盘上的文件夹；至少保留一个默认工作区。
  bool removeWorkspace(String workspaceId) {
    if (_busy) return false;
    final int index = _workspaces.indexWhere(
      (Workspace w) => w.id == workspaceId,
    );
    if (index < 0) return false;
    final bool removingActive = _activeWorkspaceId == workspaceId;
    _workspaces.removeAt(index);
    if (_workspaces.isEmpty) {
      _workspaces.add(_createWorkspace(name: '默认工作区', rootPath: null));
    }
    if (removingActive || _findWorkspace(_activeWorkspaceId) == null) {
      final Workspace next = _workspaces.first;
      _activeWorkspaceId = next.id;
      _activeChatId = next.chats.first.id;
      _activeSession = next.chats.first;
    }
    notifyListeners();
    unawaited(saveWorkspacesNow());
    return true;
  }

  String _basename(String path) {
    final String normalized = path.replaceAll('\\', '/');
    final List<String> parts = normalized
        .split('/')
        .where((String part) => part.trim().isNotEmpty)
        .toList();
    if (parts.isEmpty) return '新工作区';
    return parts.last;
  }

  /// 发送一条用户消息；返回的 Future 在本次回复结束、停止或出错时完成。
  Future<SendOutcome> send(
    String rawText, {
    List<ChatAttachment> attachments = const <ChatAttachment>[],
  }) {
    if (_busy) return Future<SendOutcome>.value(SendOutcome.validationFailed);
    final String text = rawText.trim();
    if (text.isEmpty && attachments.isEmpty) {
      return Future<SendOutcome>.value(SendOutcome.validationFailed);
    }

    final String base = _settings.baseUrl.trim();
    final String model = _settings.model.trim();
    if (base.isEmpty) {
      _setStatus(ChatStatusKind.error, '请先填写 Base URL');
      return Future<SendOutcome>.value(SendOutcome.validationFailed);
    }
    if (model.isEmpty) {
      _setStatus(ChatStatusKind.error, '请先填写模型名称');
      return Future<SendOutcome>.value(SendOutcome.validationFailed);
    }
    if (!isValidBaseUrl(base)) {
      _setStatus(ChatStatusKind.error, 'Base URL 需以 http:// 或 https:// 开头');
      return Future<SendOutcome>.value(SendOutcome.validationFailed);
    }

    _settings = _settings.copyWith(
      baseUrl: base,
      model: model,
      apiKey: _settings.apiKey.trim(),
    );
    unawaited(saveNow()); // 配置合法时立即保存

    if (_activeSession.isUntitled) {
      final String title = _deriveTitle(text, attachments);
      if (title.isNotEmpty) _activeSession.title = title;
    }
    final String userContent = buildUserContentWithAttachments(
      text,
      attachments,
    );
    _activeSession.turns.add(ChatTurn(role: 'user', content: userContent));
    _activeSession.messages.add(
      ChatMessage(
        id: _nextId++,
        kind: ChatKind.user,
        content: text,
        attachments: List<ChatAttachment>.unmodifiable(attachments),
      ),
    );

    _busy = true;
    _cancelRequested = false;
    _executingTools = false;
    _runHadOutput = false;
    _toolRounds = 0;
    _pendingToolCalls = const <LlmToolCall>[];
    _statusKind = ChatStatusKind.busy;
    _statusText = '正在回复…';
    _activeSession.updatedAt = DateTime.now();
    _scheduleWorkspaceSave();

    final Completer<SendOutcome> completer = Completer<SendOutcome>();
    _sendCompleter = completer;
    _startAssistantRound();
    return completer.future;
  }

  String _deriveTitle(String text, List<ChatAttachment> attachments) {
    String source = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (source.isEmpty && attachments.isNotEmpty) {
      source = attachments.first.name;
    }
    if (source.isEmpty) return '';
    final List<int> runes = source.runes.toList();
    if (runes.length <= 28) return source;
    return '${String.fromCharCodes(runes.take(28))}…';
  }

  void _startAssistantRound() {
    _activeSession.messages.add(
      ChatMessage(id: _nextId++, kind: ChatKind.assistant, streaming: true),
    );
    _pendingToolCalls = const <LlmToolCall>[];
    notifyListeners();
    _requestRound();
  }

  void _requestRound() {
    final List<LlmToolDefinition> tools = canUseWorkspaceTools
        ? workspaceToolDefinitions
        : const <LlmToolDefinition>[];
    final String? systemPrompt = canUseWorkspaceTools
        ? workspaceSystemPrompt(activeWorkspace.rootPath!.trim())
        : null;
    final List<ChatTurn> snapshot = List<ChatTurn>.of(_activeSession.turns);
    final Settings snapshotSettings = _settings;
    try {
      final Stream<LlmEvent> stream = _client.streamChat(
        settings: snapshotSettings,
        messages: snapshot,
        tools: tools,
        systemPrompt: systemPrompt,
      );
      _subscription = stream.listen(
        _onEvent,
        onError: (Object error, StackTrace stackTrace) {
          _finishWithError(_errorText(error));
        },
        onDone: _onDone,
        cancelOnError: false,
      );
    } catch (e) {
      _finishWithError(_errorText(e));
    }
  }

  /// 停止当前生成：保留已收到的内容并追加提示。
  void stop() {
    if (!_busy || _cancelRequested) return;
    _cancelRequested = true;
    if (_executingTools) {
      // 工具循环会在当前调用结束后发现取消标记并收尾。
      return;
    }
    final StreamSubscription<LlmEvent>? sub = _subscription;
    _subscription = null;
    sub?.cancel();
    final ChatMessage? ai = _activeAssistantMessage();
    _finalizeRoundNormally(ai, stopped: true);
    _statusKind = ChatStatusKind.stopped;
    _statusText = '已停止';
    _complete(SendOutcome.stopped);
  }

  /// 清空当前聊天与多轮上下文，发送进行中不可用。
  void clear() {
    if (_busy) return;
    _activeSession.messages.clear();
    _activeSession.turns.clear();
    _activeSession.updatedAt = DateTime.now();
    _statusKind = ChatStatusKind.idle;
    _statusText = '就绪';
    notifyListeners();
    unawaited(saveWorkspacesNow());
  }

  void _onEvent(LlmEvent event) {
    if (!_busy) return;
    switch (event.kind) {
      case LlmEventKind.content:
      case LlmEventKind.reasoning:
        if (event.text.isEmpty) return;
        final ChatMessage? ai = _activeAssistantMessage();
        if (ai == null) return;
        if (event.kind == LlmEventKind.content) {
          ai.content += event.text;
        } else {
          ai.reasoning += event.text;
        }
        _runHadOutput = true;
        notifyListeners();
      case LlmEventKind.toolCalls:
        if (event.toolCalls.isEmpty) return;
        final ChatMessage? ai = _activeAssistantMessage();
        if (ai == null) return;
        final List<LlmToolCall> normalized = <LlmToolCall>[];
        for (final LlmToolCall call in event.toolCalls) {
          final String id = call.id.trim().isEmpty
              ? 'call_${_nextId++}'
              : call.id.trim();
          final LlmToolCall next = LlmToolCall(
            id: id,
            name: call.name,
            arguments: call.arguments,
          );
          normalized.add(next);
          ai.toolCalls.add(
            ChatToolCallRecord(
              id: next.id,
              name: next.name,
              arguments: next.arguments,
            ),
          );
        }
        _pendingToolCalls = List<LlmToolCall>.unmodifiable(normalized);
        _runHadOutput = true;
        notifyListeners();
      case LlmEventKind.error:
        _finishWithError(event.text);
      case LlmEventKind.done:
        _onRoundDone();
    }
  }

  void _onDone() {
    if (!_busy) return;
    _onRoundDone();
  }

  ChatMessage? _activeAssistantMessage() {
    if (_activeSession.messages.isEmpty) return null;
    final ChatMessage last = _activeSession.messages.last;
    if (last.kind == ChatKind.assistant && last.streaming) return last;
    return null;
  }

  void _onRoundDone() {
    if (!_busy) return;
    _subscription = null;
    if (_cancelRequested) {
      stopCompletion();
      return;
    }
    final ChatMessage? ai = _activeAssistantMessage();
    final List<LlmToolCall> calls = List<LlmToolCall>.of(_pendingToolCalls);
    _pendingToolCalls = const <LlmToolCall>[];
    if (ai != null && calls.isNotEmpty) {
      ai.streaming = false;
      _activeSession.turns.add(
        ChatTurn(role: 'assistant', content: ai.content, toolCalls: calls),
      );
      _touchSession();
      notifyListeners();
      _executingTools = true;
      unawaited(_executeToolCalls(ai, calls));
      return;
    }
    _finalizeRoundNormally(ai, stopped: false);
    _statusKind = ChatStatusKind.idle;
    _statusText = '就绪';
    _complete(SendOutcome.completed);
  }

  /// 取消流式生成后的收尾。
  void stopCompletion() {
    final ChatMessage? ai = _activeAssistantMessage();
    _finalizeRoundNormally(ai, stopped: true);
    _statusKind = ChatStatusKind.stopped;
    _statusText = '已停止';
    _complete(SendOutcome.stopped);
  }

  void _finalizeRoundNormally(ChatMessage? ai, {required bool stopped}) {
    if (ai == null) return;
    ai.streaming = false;
    final bool hadOutput =
        ai.content.isNotEmpty ||
        ai.reasoning.isNotEmpty ||
        ai.toolCalls.isNotEmpty;
    if (!hadOutput) {
      _activeSession.messages.remove(ai);
      _activeSession.messages.add(
        ChatMessage(
          id: _nextId++,
          kind: ChatKind.notice,
          content: stopped ? '已停止，未收到任何内容' : '服务端未返回任何内容',
        ),
      );
    } else {
      if (ai.content.isNotEmpty) {
        _activeSession.turns.add(
          ChatTurn(role: 'assistant', content: ai.content),
        );
      }
      if (stopped && ai.content.isNotEmpty) {
        _activeSession.messages.add(
          ChatMessage(id: _nextId++, kind: ChatKind.notice, content: '已停止生成'),
        );
      }
    }
    _touchSession();
  }

  Future<void> _executeToolCalls(
    ChatMessage ai,
    List<LlmToolCall> calls,
  ) async {
    final String? root = activeWorkspace.rootPath;
    final WorkspaceToolExecutor? executor =
        root != null && root.trim().isNotEmpty
        ? WorkspaceToolExecutor(
            rootPath: root.trim(),
            fileService: _workspaceFileService,
          )
        : null;

    for (final LlmToolCall call in calls) {
      if (!_busy) return;
      final ChatToolCallRecord? record = _findRecord(ai, call);
      if (_cancelRequested) {
        if (record != null) {
          record.running = false;
          record.isError = true;
          record.output = '已停止';
        }
        continue;
      }
      WorkspaceToolResult result;
      if (executor == null) {
        result = const WorkspaceToolResult(
          output: '错误：当前工作区未绑定文件夹，无法执行文件工具',
          isError: true,
        );
      } else {
        try {
          result = await executor.execute(call);
        } catch (e) {
          result = WorkspaceToolResult(output: '错误：$e', isError: true);
        }
      }
      if (!_busy) return;
      if (record != null) {
        record.running = false;
        record.isError = result.isError;
        record.output = result.output;
      }
      _activeSession.turns.add(
        ChatTurn(
          role: 'tool',
          content: result.output,
          toolCallId: call.id,
          name: call.name,
        ),
      );
      _runHadOutput = true;
      _touchSession();
      notifyListeners();
    }

    _executingTools = false;
    if (!_busy) return;
    if (_cancelRequested) {
      _statusKind = ChatStatusKind.stopped;
      _statusText = '已停止';
      _complete(SendOutcome.stopped);
      return;
    }
    _toolRounds++;
    if (_toolRounds >= _maxToolRounds) {
      _activeSession.messages.add(
        ChatMessage(
          id: _nextId++,
          kind: ChatKind.error,
          content: '工具调用轮次过多，已停止执行',
        ),
      );
      _statusKind = ChatStatusKind.error;
      _statusText = '请求出错';
      _touchSession();
      _complete(
        _runHadOutput
            ? SendOutcome.failedWithOutput
            : SendOutcome.failedNoOutput,
      );
      return;
    }
    _startAssistantRound();
  }

  ChatToolCallRecord? _findRecord(ChatMessage ai, LlmToolCall call) {
    for (final ChatToolCallRecord record in ai.toolCalls) {
      if (record.id == call.id) return record;
    }
    return null;
  }

  void _finishWithError(String message) {
    if (!_busy) return;
    final StreamSubscription<LlmEvent>? sub = _subscription;
    _subscription = null;
    sub?.cancel();
    _executingTools = false;

    final ChatMessage? ai = _activeAssistantMessage();
    bool roundHadOutput = false;
    if (ai != null) {
      ai.streaming = false;
      roundHadOutput =
          ai.content.isNotEmpty ||
          ai.reasoning.isNotEmpty ||
          ai.toolCalls.isNotEmpty;
      if (roundHadOutput) {
        if (ai.toolCalls.isNotEmpty) {
          final List<LlmToolCall> calls = _pendingToolCalls.isNotEmpty
              ? _pendingToolCalls
              : <LlmToolCall>[
                  for (final ChatToolCallRecord record in ai.toolCalls)
                    LlmToolCall(
                      id: record.id,
                      name: record.name,
                      arguments: record.arguments,
                    ),
                ];
          _activeSession.turns.add(
            ChatTurn(role: 'assistant', content: ai.content, toolCalls: calls),
          );
          for (final ChatToolCallRecord record in ai.toolCalls) {
            if (record.running) {
              record.running = false;
              record.isError = true;
              record.output = '请求中断';
            }
          }
        } else if (ai.content.isNotEmpty) {
          _activeSession.turns.add(
            ChatTurn(role: 'assistant', content: ai.content),
          );
        }
      } else {
        _activeSession.messages.remove(ai);
        if (!_runHadOutput &&
            _activeSession.turns.isNotEmpty &&
            _activeSession.turns.last.role == 'user') {
          _activeSession.turns.removeLast();
        }
      }
    }
    _pendingToolCalls = const <LlmToolCall>[];
    _activeSession.messages.add(
      ChatMessage(id: _nextId++, kind: ChatKind.error, content: message),
    );
    _statusKind = ChatStatusKind.error;
    _statusText = '请求出错';
    _touchSession();
    _complete(
      _runHadOutput || roundHadOutput
          ? SendOutcome.failedWithOutput
          : SendOutcome.failedNoOutput,
    );
  }

  void _complete(SendOutcome outcome) {
    _busy = false;
    _subscription = null;
    _executingTools = false;
    _pendingToolCalls = const <LlmToolCall>[];
    notifyListeners();
    unawaited(saveWorkspacesNow());
    final Completer<SendOutcome>? c = _sendCompleter;
    _sendCompleter = null;
    if (c != null && !c.isCompleted) c.complete(outcome);
  }

  void _setStatus(ChatStatusKind kind, String text) {
    _statusKind = kind;
    _statusText = text;
    notifyListeners();
  }

  String _errorText(Object e) => e is LlmException ? e.message : e.toString();

  @override
  void dispose() {
    _saveDebounce?.cancel();
    _workspaceSaveDebounce?.cancel();
    final StreamSubscription<LlmEvent>? sub = _subscription;
    _subscription = null;
    sub?.cancel();
    unawaited(_ignoreErrors(_store.save(_settings)));
    unawaited(saveWorkspacesNow());
    _client.close();
    super.dispose();
  }

  static Future<void> _ignoreErrors(Future<void> future) async {
    try {
      await future;
    } catch (_) {}
  }
}
