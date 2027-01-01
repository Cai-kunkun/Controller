import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:llm_chat_flutter/src/models/chat_models.dart';
import 'package:llm_chat_flutter/src/models/settings.dart';
import 'package:llm_chat_flutter/src/models/workspace_models.dart';
import 'package:llm_chat_flutter/src/services/llm_client.dart';
import 'package:llm_chat_flutter/src/services/workspace_file_service_io.dart';
import 'package:llm_chat_flutter/src/state/chat_controller.dart';

import 'support/fakes.dart';

void main() {
  late FakeLlmClient client;
  late MemorySettingsStore store;
  late MemoryWorkspaceStore workspaceStore;
  late ChatController controller;
  late Directory temp;

  Settings baseSettings() =>
      Settings.defaults.copyWith(apiKey: 'sk-test', model: 'm1');

  setUp(() {
    client = FakeLlmClient();
    store = MemorySettingsStore(baseSettings());
    workspaceStore = MemoryWorkspaceStore();
    temp = Directory.systemTemp.createTempSync('controller_workspace_test_');
    controller = ChatController(
      client: client,
      store: store,
      settings: baseSettings(),
      workspaceStore: workspaceStore,
      workspaceFileService: const IoWorkspaceFileService(),
    );
  });

  tearDown(() {
    controller.dispose();
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  Future<void> finishReply(String content) async {
    client.add(LlmEvent(LlmEventKind.content, content));
    client.add(const LlmEvent(LlmEventKind.done));
  }

  test('default workspace has one untitled chat and no file tools', () async {
    expect(controller.workspaces, hasLength(1));
    expect(controller.activeWorkspace.name, '默认工作区');
    expect(controller.activeWorkspace.rootPath, isNull);
    expect(controller.activeChat.title, '新聊天');
    expect(controller.canUseWorkspaceTools, isFalse);

    final Future<SendOutcome> future = controller.send('你好');
    expect(client.calls.single.tools, isEmpty);
    expect(client.calls.single.systemPrompt, isNull);
    await finishReply('你好呀');
    expect(await future, SendOutcome.completed);
    expect(controller.activeChat.title, '你好');
  });

  test('workspace and chat lifecycle persists and restores messages', () async {
    final Workspace? workspace = controller.addWorkspace(
      name: '项目',
      rootPath: temp.path,
    );
    expect(workspace, isNotNull);
    expect(controller.workspaces, hasLength(2));
    expect(controller.activeWorkspace.id, workspace!.id);
    expect(controller.activeWorkspace.rootPath, temp.path);
    expect(controller.canUseWorkspaceTools, isTrue);
    final String firstChatId = controller.activeChatId;

    expect(controller.addWorkspace(name: '重复', rootPath: temp.path), isNull);

    final Future<SendOutcome> future = controller.send('第一段对话');
    expect(client.calls.single.tools, hasLength(5));
    expect(client.calls.single.systemPrompt, contains(temp.path));
    await finishReply('第一段回答');
    expect(await future, SendOutcome.completed);
    expect(controller.activeChat.title, '第一段对话');
    expect(controller.messages, hasLength(2));

    final ChatSession? second = controller.newChat();
    expect(second, isNotNull);
    expect(controller.activeChatId, second!.id);
    expect(controller.messages, isEmpty);
    expect(controller.activeChat.title, '新聊天');
    expect(workspace.chats, hasLength(2));

    expect(controller.selectChat(workspace.id, firstChatId), isTrue);
    expect(controller.messages, hasLength(2));
    expect(controller.messages.last.content, '第一段回答');
    expect(controller.history, hasLength(2));

    expect(controller.renameChat(workspace.id, firstChatId, '重命名的聊天'), isTrue);
    expect(controller.activeChat.title, '重命名的聊天');
    await controller.saveWorkspacesNow();
    final WorkspaceState saved = workspaceStore.saved!;
    expect(saved.workspaces, hasLength(2));
    expect(saved.activeWorkspaceId, workspace.id);
    expect(saved.activeChatId, firstChatId);
    expect(saved.workspaces.last.rootPath, temp.path);

    expect(controller.deleteChat(workspace.id, second.id), isTrue);
    expect(workspace.chats, hasLength(1));
    expect(controller.activeChatId, firstChatId);

    expect(controller.deleteChat(workspace.id, firstChatId), isTrue);
    expect(workspace.chats, hasLength(1));
    expect(controller.activeChatId, isNot(firstChatId));
    expect(controller.messages, isEmpty);

    final Workspace? secondWorkspace = controller.addWorkspace(
      name: '另一个',
      rootPath: null,
    );
    expect(secondWorkspace, isNotNull);
    final File marker = File('${temp.path}/marker.txt')
      ..writeAsStringSync('keep');
    expect(controller.removeWorkspace(workspace.id), isTrue);
    expect(marker.existsSync(), isTrue);
    expect(controller.workspaces, hasLength(2));
    expect(controller.activeWorkspace.id, secondWorkspace!.id);
  });

  test(
    'tool loop executes workspace tools and feeds results into next round',
    () async {
      await File('${temp.path}/note.txt').writeAsString('hello workspace\n');
      final Workspace workspace = controller.addWorkspace(
        name: '项目',
        rootPath: temp.path,
      )!;

      final Future<SendOutcome> future = controller.send('读取 note.txt 并写入摘要');
      expect(client.calls, hasLength(1));
      expect(
        client.calls.first.tools.map((LlmToolDefinition t) => t.name).toList(),
        <String>[
          'list_directory',
          'read_file',
          'write_file',
          'edit_file',
          'search_files',
        ],
      );
      expect(client.calls.first.systemPrompt, contains(temp.path));

      client.add(
        LlmEvent(LlmEventKind.toolCalls, '', <LlmToolCall>[
          LlmToolCall(
            id: 'call_read',
            name: 'read_file',
            arguments: jsonEncode(<String, String>{'path': 'note.txt'}),
          ),
          LlmToolCall(
            id: 'call_write',
            name: 'write_file',
            arguments: jsonEncode(<String, String>{
              'path': 'out/summary.txt',
              'content': 'summary',
            }),
          ),
        ]),
      );
      client.add(const LlmEvent(LlmEventKind.done));
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(controller.busy, isTrue);
      expect(client.calls, hasLength(2));
      expect(client.calls[1].tools, hasLength(5));
      final LlmCall secondCall = client.calls[1];
      expect(secondCall.messages.map((ChatTurn t) => t.role).toList(), <String>[
        'user',
        'assistant',
        'tool',
        'tool',
      ]);
      expect(secondCall.messages[1].toolCalls, hasLength(2));
      expect(secondCall.messages[2].toolCallId, 'call_read');
      expect(secondCall.messages[2].content, contains('hello workspace'));
      expect(secondCall.messages[3].toolCallId, 'call_write');
      expect(secondCall.messages[3].content, contains('已写入 out/summary.txt'));

      final ChatMessage toolMessage = controller.messages[1];
      expect(toolMessage.kind, ChatKind.assistant);
      expect(toolMessage.toolCalls, hasLength(2));
      expect(toolMessage.toolCalls[0].running, isFalse);
      expect(toolMessage.toolCalls[0].isError, isFalse);
      expect(toolMessage.toolCalls[0].output, contains('hello workspace'));
      expect(toolMessage.toolCalls[1].output, contains('已写入'));
      expect(controller.messages.length, 3);
      expect(controller.messages.last.kind, ChatKind.assistant);
      expect(controller.messages.last.streaming, isTrue);
      expect(
        File('${temp.path}/out/summary.txt').readAsStringSync(),
        'summary',
      );

      client.add(const LlmEvent(LlmEventKind.content, '已读取并写入摘要'));
      client.add(const LlmEvent(LlmEventKind.done));
      expect(await future, SendOutcome.completed);
      expect(controller.busy, isFalse);
      expect(controller.messages.last.content, '已读取并写入摘要');
      expect(controller.activeChat.turns, hasLength(5));
      expect(workspace.chats.single.turns.last.role, 'assistant');
      expect(
        workspaceStore.saved!.workspaces
            .firstWhere((Workspace w) => w.id == workspace.id)
            .chats
            .single
            .messages[1]
            .toolCalls,
        hasLength(2),
      );
    },
  );

  test(
    'tool execution errors are returned to the model without ending the run',
    () async {
      controller.addWorkspace(name: '项目', rootPath: temp.path);
      final Future<SendOutcome> future = controller.send('读取不存在的文件');

      client.add(
        LlmEvent(LlmEventKind.toolCalls, '', const <LlmToolCall>[
          LlmToolCall(
            id: 'call_missing',
            name: 'read_file',
            arguments: '{"path":"missing.txt"}',
          ),
        ]),
      );
      client.add(const LlmEvent(LlmEventKind.done));
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(client.calls, hasLength(2));
      final ChatTurn toolTurn = client.calls[1].messages.last;
      expect(toolTurn.role, 'tool');
      expect(toolTurn.content, contains('文件不存在'));
      expect(controller.messages[1].toolCalls.single.isError, isTrue);
      expect(controller.messages[1].toolCalls.single.running, isFalse);

      await finishReply('文件不存在');
      expect(await future, SendOutcome.completed);
      expect(controller.messages.last.content, '文件不存在');
    },
  );

  test('stops after too many tool rounds and reports an error', () async {
    controller.addWorkspace(name: '项目', rootPath: temp.path);
    final Future<SendOutcome> future = controller.send('loop');

    for (int i = 0; i < 12; i++) {
      client.add(
        const LlmEvent(LlmEventKind.toolCalls, '', <LlmToolCall>[
          LlmToolCall(id: 'call_loop', name: 'list_directory', arguments: '{}'),
        ]),
      );
      client.add(const LlmEvent(LlmEventKind.done));
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    expect(client.calls, hasLength(12));
    final SendOutcome outcome = await future;
    expect(outcome, SendOutcome.failedWithOutput);
    expect(controller.busy, isFalse);
    expect(controller.messages.last.kind, ChatKind.error);
    expect(controller.messages.last.content, contains('轮次过多'));
  });

  test(
    'selecting or creating chats is refused while a reply is streaming',
    () async {
      final String initialChat = controller.activeChatId;
      final Future<SendOutcome> future = controller.send('hi');
      expect(controller.newChat(), isNull);
      expect(
        controller.deleteChat(controller.activeWorkspaceId, initialChat),
        isFalse,
      );
      expect(
        controller.selectChat(controller.activeWorkspaceId, initialChat),
        isFalse,
      );
      expect(controller.removeWorkspace(controller.activeWorkspaceId), isFalse);
      await finishReply('ok');
      expect(await future, SendOutcome.completed);
      expect(controller.newChat(), isNotNull);
    },
  );
}
