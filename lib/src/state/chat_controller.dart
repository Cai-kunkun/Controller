import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../models/chat_models.dart';
import '../models/settings.dart';
import '../services/endpoint.dart';
import '../services/llm_client.dart';
import '../services/settings_store.dart';

/// 一次发送请求的最终结果，供界面决定是否回填输入框。
enum SendOutcome {
  completed,
  stopped,
  failedNoOutput,
  failedWithOutput,
  validationFailed,
}

enum ChatStatusKind { idle, busy, stopped, error }

/// 聊天状态控制器：管理消息列表、多轮历史、流式订阅与配置保存。
class ChatController extends ChangeNotifier {
  ChatController({
    required LlmClient client,
    required SettingsStore store,
    required Settings settings,
  }) : _client = client,
       _store = store,
       _settings = settings;

  final LlmClient _client;
  final SettingsStore _store;

  Settings _settings;
  final List<ChatMessage> _messages = <ChatMessage>[];
  final List<ChatTurn> _history = <ChatTurn>[];
  late final UnmodifiableListView<ChatMessage> _messagesView =
      UnmodifiableListView<ChatMessage>(_messages);
  late final UnmodifiableListView<ChatTurn> _historyView =
      UnmodifiableListView<ChatTurn>(_history);

  bool _busy = false;
  bool _cancelRequested = false;
  String _statusText = '就绪';
  ChatStatusKind _statusKind = ChatStatusKind.idle;
  int _nextId = 1;
  StreamSubscription<LlmEvent>? _subscription;
  Completer<SendOutcome>? _sendCompleter;
  Timer? _saveDebounce;

  Settings get settings => _settings;
  List<ChatMessage> get messages => _messagesView;
  List<ChatTurn> get history => _historyView;
  bool get busy => _busy;
  String get statusText => _statusText;
  ChatStatusKind get statusKind => _statusKind;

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

    _history.add(
      ChatTurn(
        role: 'user',
        content: buildUserContentWithAttachments(text, attachments),
      ),
    );
    _messages.add(
      ChatMessage(
        id: _nextId++,
        kind: ChatKind.user,
        content: text,
        attachments: List<ChatAttachment>.unmodifiable(attachments),
      ),
    );
    _messages.add(
      ChatMessage(id: _nextId++, kind: ChatKind.assistant, streaming: true),
    );

    _busy = true;
    _cancelRequested = false;
    _statusKind = ChatStatusKind.busy;
    _statusText = '正在回复…';

    final Completer<SendOutcome> completer = Completer<SendOutcome>();
    _sendCompleter = completer;
    notifyListeners();

    final List<ChatTurn> snapshot = List<ChatTurn>.of(_history);
    final Settings snapshotSettings = _settings;
    try {
      final Stream<LlmEvent> stream = _client.streamChat(
        settings: snapshotSettings,
        messages: snapshot,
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
    return completer.future;
  }

  /// 停止当前生成：保留已收到的内容并追加提示。
  void stop() {
    if (!_busy || _cancelRequested) return;
    _cancelRequested = true;
    final StreamSubscription<LlmEvent>? sub = _subscription;
    _subscription = null;
    sub?.cancel();
    _finalizeAssistant(stopped: true);
    _statusKind = ChatStatusKind.stopped;
    _statusText = '已停止';
    _complete(SendOutcome.stopped);
  }

  /// 清空对话与多轮上下文，发送进行中不可用。
  void clear() {
    if (_busy) return;
    _messages.clear();
    _history.clear();
    _statusKind = ChatStatusKind.idle;
    _statusText = '就绪';
    notifyListeners();
  }

  void _onEvent(LlmEvent event) {
    if (!_busy) return;
    switch (event.kind) {
      case LlmEventKind.content:
      case LlmEventKind.reasoning:
        if (event.text.isEmpty) return;
        final int idx = _activeAssistantIndex();
        if (idx < 0) return;
        final ChatMessage ai = _messages[idx];
        if (event.kind == LlmEventKind.content) {
          ai.content += event.text;
        } else {
          ai.reasoning += event.text;
        }
        notifyListeners();
      case LlmEventKind.error:
        _finishWithError(event.text);
      case LlmEventKind.done:
        _finishNormally();
    }
  }

  void _onDone() {
    if (!_busy) return;
    _finishNormally();
  }

  int _activeAssistantIndex() {
    if (_messages.isEmpty) return -1;
    final ChatMessage last = _messages.last;
    if (last.kind == ChatKind.assistant && last.streaming) {
      return _messages.length - 1;
    }
    return -1;
  }

  void _finalizeAssistant({required bool stopped}) {
    final int idx = _activeAssistantIndex();
    if (idx < 0) return;
    final ChatMessage ai = _messages[idx];
    ai.streaming = false;
    final bool hadOutput = ai.content.isNotEmpty || ai.reasoning.isNotEmpty;
    if (!hadOutput) {
      _messages.removeAt(idx);
      _messages.add(
        ChatMessage(
          id: _nextId++,
          kind: ChatKind.notice,
          content: stopped ? '已停止，未收到任何内容' : '服务端未返回任何内容',
        ),
      );
    } else {
      if (ai.content.isNotEmpty) {
        _history.add(ChatTurn(role: 'assistant', content: ai.content));
      }
      if (stopped && ai.content.isNotEmpty) {
        _messages.add(
          ChatMessage(id: _nextId++, kind: ChatKind.notice, content: '已停止生成'),
        );
      }
    }
  }

  void _finishNormally() {
    if (!_busy) return;
    final bool stopped = _cancelRequested;
    _finalizeAssistant(stopped: stopped);
    _statusKind = stopped ? ChatStatusKind.stopped : ChatStatusKind.idle;
    _statusText = stopped ? '已停止' : '就绪';
    _complete(stopped ? SendOutcome.stopped : SendOutcome.completed);
  }

  void _finishWithError(String message) {
    if (!_busy) return;
    final StreamSubscription<LlmEvent>? sub = _subscription;
    _subscription = null;
    sub?.cancel();

    final int idx = _activeAssistantIndex();
    bool hadOutput = false;
    if (idx >= 0) {
      final ChatMessage ai = _messages[idx];
      ai.streaming = false;
      hadOutput = ai.content.isNotEmpty || ai.reasoning.isNotEmpty;
      if (hadOutput) {
        if (ai.content.isNotEmpty) {
          _history.add(ChatTurn(role: 'assistant', content: ai.content));
        }
      } else {
        _messages.removeAt(idx);
        if (_history.isNotEmpty && _history.last.role == 'user') {
          _history.removeLast();
        }
      }
    }
    _messages.add(
      ChatMessage(id: _nextId++, kind: ChatKind.error, content: message),
    );
    _statusKind = ChatStatusKind.error;
    _statusText = '请求出错';
    _complete(
      hadOutput ? SendOutcome.failedWithOutput : SendOutcome.failedNoOutput,
    );
  }

  void _complete(SendOutcome outcome) {
    _busy = false;
    _subscription = null;
    notifyListeners();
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
    final StreamSubscription<LlmEvent>? sub = _subscription;
    _subscription = null;
    sub?.cancel();
    unawaited(_ignoreErrors(_store.save(_settings)));
    _client.close();
    super.dispose();
  }

  static Future<void> _ignoreErrors(Future<void> future) async {
    try {
      await future;
    } catch (_) {}
  }
}
