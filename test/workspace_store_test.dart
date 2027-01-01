import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:llm_chat_flutter/src/models/chat_models.dart';
import 'package:llm_chat_flutter/src/models/workspace_models.dart';
import 'package:llm_chat_flutter/src/services/workspace_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'WorkspaceState JSON round trip keeps sessions, messages and tool calls',
    () {
      final DateTime now = DateTime.utc(2027, 1, 2, 12, 30);
      final ChatSession session = ChatSession(
        id: 'c1',
        title: '检查文件',
        createdAt: now,
        updatedAt: now,
        messages: <ChatMessage>[
          ChatMessage(
            id: 1,
            kind: ChatKind.user,
            content: '读取 README',
            attachments: const <ChatAttachment>[
              ChatAttachment(name: 'notes.md', content: '# 笔记', byteLength: 8),
            ],
          ),
          ChatMessage(
            id: 2,
            kind: ChatKind.assistant,
            content: '已读取',
            reasoning: '先查看目录',
            toolCalls: <ChatToolCallRecord>[
              ChatToolCallRecord(
                id: 'call_1',
                name: 'read_file',
                arguments: '{"path":"README.md"}',
                output: '文件：README.md',
                running: false,
              ),
            ],
          ),
        ],
        turns: const <ChatTurn>[
          ChatTurn(role: 'user', content: '读取 README'),
          ChatTurn(
            role: 'assistant',
            content: '',
            toolCalls: <LlmToolCall>[
              LlmToolCall(
                id: 'call_1',
                name: 'read_file',
                arguments: '{"path":"README.md"}',
              ),
            ],
          ),
          ChatTurn(
            role: 'tool',
            content: '文件：README.md',
            toolCallId: 'call_1',
            name: 'read_file',
          ),
        ],
      );
      final WorkspaceState state = WorkspaceState(
        workspaces: <Workspace>[
          Workspace(
            id: 'w1',
            name: '项目',
            rootPath: r'F:\project\demo',
            createdAt: now,
            chats: <ChatSession>[session],
          ),
        ],
        activeWorkspaceId: 'w1',
        activeChatId: 'c1',
      );

      final WorkspaceState restored = WorkspaceState.fromJson(
        jsonDecode(jsonEncode(state.toJson())) as Map<String, dynamic>,
      );
      expect(restored.activeWorkspaceId, 'w1');
      expect(restored.activeChatId, 'c1');
      expect(restored.workspaces, hasLength(1));
      final Workspace workspace = restored.workspaces.single;
      expect(workspace.name, '项目');
      expect(workspace.rootPath, r'F:\project\demo');
      final ChatSession restoredSession = workspace.chats.single;
      expect(restoredSession.title, '检查文件');
      expect(restoredSession.messages, hasLength(2));
      expect(
        restoredSession.messages.first.attachments.single.name,
        'notes.md',
      );
      final ChatMessage assistant = restoredSession.messages.last;
      expect(assistant.reasoning, '先查看目录');
      expect(assistant.toolCalls.single.name, 'read_file');
      expect(assistant.toolCalls.single.output, '文件：README.md');
      expect(assistant.toolCalls.single.running, isFalse);
      expect(restoredSession.turns, hasLength(3));
      expect(restoredSession.turns[1].toolCalls.single.id, 'call_1');
      expect(restoredSession.turns[2].role, 'tool');
      expect(restoredSession.turns[2].toolCallId, 'call_1');
    },
  );

  test(
    'DeviceWorkspaceStore saves and loads through shared preferences',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final DeviceWorkspaceStore store = DeviceWorkspaceStore();
      expect(await store.load(), isNull);

      final DateTime now = DateTime.utc(2027, 1, 2);
      final WorkspaceState state = WorkspaceState(
        workspaces: <Workspace>[
          Workspace(
            id: 'w1',
            name: 'demo',
            rootPath: '/tmp/demo',
            createdAt: now,
            chats: <ChatSession>[
              ChatSession(
                id: 'c1',
                title: '新聊天',
                createdAt: now,
                updatedAt: now,
              ),
            ],
          ),
        ],
        activeWorkspaceId: 'w1',
        activeChatId: 'c1',
      );
      await store.save(state);
      final WorkspaceState? loaded = await store.load();
      expect(loaded, isNotNull);
      expect(loaded!.workspaces.single.rootPath, '/tmp/demo');
      expect(loaded.activeChatId, 'c1');
    },
  );

  test('DeviceWorkspaceStore returns null for corrupted data', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      DeviceWorkspaceStore.defaultKey: '{bad json',
    });
    final DeviceWorkspaceStore store = DeviceWorkspaceStore();
    expect(await store.load(), isNull);
  });
}
