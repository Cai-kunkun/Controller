import 'package:flutter_test/flutter_test.dart';
import 'package:llm_chat_flutter/src/models/chat_models.dart';
import 'package:llm_chat_flutter/src/models/settings.dart';
import 'package:llm_chat_flutter/src/services/llm_client.dart';
import 'package:llm_chat_flutter/src/state/chat_controller.dart';

import 'support/fakes.dart';

void main() {
  late FakeLlmClient client;
  late MemorySettingsStore store;
  late ChatController controller;

  Settings baseSettings() =>
      Settings.defaults.copyWith(apiKey: 'sk-test', model: 'm1');

  setUp(() {
    client = FakeLlmClient();
    store = MemorySettingsStore(baseSettings());
    controller = ChatController(
      client: client,
      store: store,
      settings: baseSettings(),
    );
  });

  tearDown(() {
    controller.dispose();
  });

  test('send streams reasoning and content, then finalizes history', () async {
    final Future<SendOutcome> future = controller.send('你好');
    expect(controller.busy, isTrue);
    expect(controller.messages, hasLength(2));
    expect(controller.messages[0].kind, ChatKind.user);
    expect(controller.messages[1].kind, ChatKind.assistant);
    expect(controller.messages[1].streaming, isTrue);
    expect(controller.statusKind, ChatStatusKind.busy);

    client.add(const LlmEvent(LlmEventKind.reasoning, '思考'));
    client.add(const LlmEvent(LlmEventKind.content, '你'));
    client.add(const LlmEvent(LlmEventKind.content, '好'));
    expect(controller.messages[1].reasoning, '思考');
    expect(controller.messages[1].content, '你好');

    client.add(const LlmEvent(LlmEventKind.done));
    final SendOutcome outcome = await future;
    expect(outcome, SendOutcome.completed);
    expect(controller.busy, isFalse);
    expect(controller.messages[1].streaming, isFalse);
    expect(controller.statusKind, ChatStatusKind.idle);
    expect(controller.statusText, '就绪');
    expect(controller.history, hasLength(2));
    expect(controller.history[0].role, 'user');
    expect(controller.history[0].content, '你好');
    expect(controller.history[1].role, 'assistant');
    expect(controller.history[1].content, '你好');

    expect(client.calls, hasLength(1));
    expect(client.calls.single.messages.single.content, '你好');
    expect(client.calls.single.settings.apiKey, 'sk-test');
  });

  test('second send carries multi-turn context', () async {
    final Future<SendOutcome> first = controller.send('第一问');
    client.add(const LlmEvent(LlmEventKind.content, '第一答'));
    client.add(const LlmEvent(LlmEventKind.done));
    await first;

    final Future<SendOutcome> second = controller.send('第二问');
    expect(client.calls, hasLength(2));
    final LlmCall call = client.calls.last;
    expect(call.messages.map((m) => m.role).toList(), <String>[
      'user',
      'assistant',
      'user',
    ]);
    expect(call.messages.map((m) => m.content).toList(), <String>[
      '第一问',
      '第一答',
      '第二问',
    ]);
    client.add(const LlmEvent(LlmEventKind.content, '第二答'));
    client.add(const LlmEvent(LlmEventKind.done));
    expect(await second, SendOutcome.completed);
    expect(controller.messages, hasLength(4));
  });

  test(
    'stop keeps partial content, adds notice and appends partial history',
    () async {
      final Future<SendOutcome> future = controller.send('讲个长故事');
      client.add(const LlmEvent(LlmEventKind.content, '很久很久以前'));
      controller.stop();
      final SendOutcome outcome = await future;
      expect(outcome, SendOutcome.stopped);
      expect(controller.busy, isFalse);
      expect(controller.statusKind, ChatStatusKind.stopped);
      expect(controller.statusText, '已停止');
      expect(controller.messages.last.kind, ChatKind.notice);
      expect(controller.messages.last.content, '已停止生成');
      final ChatMessage ai = controller.messages[1];
      expect(ai.kind, ChatKind.assistant);
      expect(ai.streaming, isFalse);
      expect(ai.content, '很久很久以前');
      expect(controller.history.last.role, 'assistant');
      expect(controller.history.last.content, '很久很久以前');
    },
  );

  test('stop before any output replaces placeholder with notice', () async {
    final Future<SendOutcome> future = controller.send('你好');
    controller.stop();
    final SendOutcome outcome = await future;
    expect(outcome, SendOutcome.stopped);
    expect(controller.messages, hasLength(2));
    expect(controller.messages[1].kind, ChatKind.notice);
    expect(controller.messages[1].content, '已停止，未收到任何内容');
    expect(controller.history, hasLength(1));
  });

  test(
    'stream error before output rolls back history and reports failedNoOutput',
    () async {
      final Future<SendOutcome> future = controller.send('会失败');
      client.addError(const LlmException('HTTP 401\ninvalid api key'));
      final SendOutcome outcome = await future;
      expect(outcome, SendOutcome.failedNoOutput);
      expect(controller.busy, isFalse);
      expect(controller.statusKind, ChatStatusKind.error);
      expect(controller.statusText, '请求出错');
      expect(controller.history, isEmpty);
      expect(controller.messages, hasLength(2));
      expect(controller.messages[0].kind, ChatKind.user);
      expect(controller.messages[1].kind, ChatKind.error);
      expect(controller.messages[1].content, 'HTTP 401\ninvalid api key');
    },
  );

  test('in-stream error event is handled as an error', () async {
    final Future<SendOutcome> future = controller.send('hi');
    client.add(const LlmEvent(LlmEventKind.error, 'rate limited'));
    expect(await future, SendOutcome.failedNoOutput);
    expect(controller.messages.last.kind, ChatKind.error);
    expect(controller.messages.last.content, 'rate limited');
    expect(controller.history, isEmpty);
  });

  test('error after partial output keeps partial answer and history', () async {
    final Future<SendOutcome> future = controller.send('hi');
    client.add(const LlmEvent(LlmEventKind.content, '部分回答'));
    client.addError(const LlmException('读取响应失败：connection reset'));
    final SendOutcome outcome = await future;
    expect(outcome, SendOutcome.failedWithOutput);
    expect(controller.messages[1].kind, ChatKind.assistant);
    expect(controller.messages[1].content, '部分回答');
    expect(controller.messages[1].streaming, isFalse);
    expect(controller.messages[2].kind, ChatKind.error);
    expect(controller.messages[2].content, contains('读取响应失败'));
    expect(controller.history, hasLength(2));
    expect(controller.history.last.content, '部分回答');
  });

  test('validation errors keep conversation untouched', () async {
    final ChatController c = ChatController(
      client: client,
      store: store,
      settings: Settings.defaults.copyWith(baseUrl: ''),
    );
    addTearDown(c.dispose);
    final SendOutcome outcome = await c.send('你好');
    expect(outcome, SendOutcome.validationFailed);
    expect(c.busy, isFalse);
    expect(c.messages, isEmpty);
    expect(c.statusKind, ChatStatusKind.error);
    expect(c.statusText, contains('Base URL'));

    c.updateSettings(baseUrl: 'ftp://example.com');
    final SendOutcome outcome2 = await c.send('你好');
    expect(outcome2, SendOutcome.validationFailed);
    expect(c.statusText, contains('http'));
    expect(client.calls, isEmpty);
  });

  test('send trims settings and saves immediately', () async {
    controller.updateSettings(
      baseUrl: '  https://api.example.com/v1  ',
      model: '  m2  ',
      apiKey: '  sk-2  ',
    );
    expect(store.saved.model, 'm1');
    final Future<SendOutcome> future = controller.send('hi');
    expect(controller.settings.baseUrl, 'https://api.example.com/v1');
    expect(controller.settings.model, 'm2');
    expect(controller.settings.apiKey, 'sk-2');
    expect(store.saved.model, 'm2');
    expect(store.saved.baseUrl, 'https://api.example.com/v1');
    expect(store.saved.apiKey, 'sk-2');
    client.add(const LlmEvent(LlmEventKind.done));
    await future;
  });

  test('updateSettings is debounced, saveNow forces persistence', () async {
    controller.updateSettings(model: 'm-new');
    expect(store.saved.model, 'm1');
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(store.saved.model, 'm-new');

    controller.updateSettings(baseUrl: 'https://api.example.com/v1');
    await controller.saveNow();
    expect(store.saved.baseUrl, 'https://api.example.com/v1');
  });

  test(
    'send injects attachments and allows attachment-only messages',
    () async {
      final Future<SendOutcome> future = controller.send(
        '',
        attachments: const <ChatAttachment>[
          ChatAttachment(name: 'notes.md', content: '# 笔记\n内容', byteLength: 12),
        ],
      );
      expect(controller.busy, isTrue);
      expect(controller.messages.first.content, '');
      expect(controller.messages.first.attachments.single.name, 'notes.md');
      final LlmCall call = client.calls.single;
      expect(call.messages.single.role, 'user');
      expect(call.messages.single.content, contains('--- 文件: notes.md ---'));
      expect(call.messages.single.content, contains('# 笔记\n内容'));
      client.add(const LlmEvent(LlmEventKind.content, '收到附件'));
      client.add(const LlmEvent(LlmEventKind.done));
      expect(await future, SendOutcome.completed);
    },
  );

  test('clear resets messages and history only when idle', () async {
    final Future<SendOutcome> first = controller.send('hi');
    client.add(const LlmEvent(LlmEventKind.content, 'hello'));
    client.add(const LlmEvent(LlmEventKind.done));
    await first;
    expect(controller.messages, isNotEmpty);
    controller.clear();
    expect(controller.messages, isEmpty);
    expect(controller.history, isEmpty);
    expect(controller.statusKind, ChatStatusKind.idle);

    final Future<SendOutcome> busy = controller.send('again');
    controller.clear();
    expect(controller.messages, isNotEmpty);
    client.add(const LlmEvent(LlmEventKind.done));
    await busy;
  });
}
