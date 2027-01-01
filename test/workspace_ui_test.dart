import 'package:flutter_test/flutter_test.dart';
import 'package:llm_chat_flutter/src/models/chat_models.dart';
import 'package:llm_chat_flutter/src/models/settings.dart';
import 'package:llm_chat_flutter/src/screens/chat_screen.dart';
import 'package:llm_chat_flutter/src/screens/files_screen.dart';
import 'package:llm_chat_flutter/src/services/llm_client.dart';
import 'package:llm_chat_flutter/src/state/chat_controller.dart';
import 'package:llm_chat_flutter/src/theme.dart';
import 'package:llm_chat_flutter/src/widgets/chat_bubble.dart';
import 'package:llm_chat_flutter/src/widgets/input_card.dart';
import 'package:llm_chat_flutter/src/widgets/workspace_sidebar.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';

void main() {
  void setSurface(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  ChatController makeController({
    required FakeLlmClient client,
    required MemorySettingsStore store,
    MemoryWorkspaceStore? workspaceStore,
    FakeWorkspaceFileService? workspaceFiles,
  }) {
    final ChatController controller = ChatController(
      client: client,
      store: store,
      settings: Settings.defaults.copyWith(apiKey: 'sk-test'),
      workspaceStore: workspaceStore,
      workspaceFileService: workspaceFiles ?? FakeWorkspaceFileService(),
    );
    addTearDown(controller.dispose);
    return controller;
  }

  testWidgets(
    'wide sidebar creates chats, adds a folder workspace and runs file tools',
    (WidgetTester tester) async {
      setSurface(tester, const Size(1200, 900));
      final FakeLlmClient client = FakeLlmClient();
      final MemorySettingsStore store = MemorySettingsStore();
      final MemoryWorkspaceStore workspaceStore = MemoryWorkspaceStore();
      final FakeWorkspaceFileService workspaceFiles =
          FakeWorkspaceFileService();
      final ChatController controller = makeController(
        client: client,
        store: store,
        workspaceStore: workspaceStore,
        workspaceFiles: workspaceFiles,
      );
      final FakeFileService files = FakeFileService()
        ..nextDirectory = r'F:\project\demo';

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: ChatScreen(
            controller: controller,
            fileService: files,
            workspaceFileService: workspaceFiles,
          ),
        ),
      );

      expect(find.byKey(workspaceSidebarKey), findsOneWidget);
      expect(find.text('Controller'), findsOneWidget);
      expect(find.text('默认工作区'), findsWidgets);
      expect(find.byKey(addWorkspaceButtonKey), findsOneWidget);

      final String defaultChatId = controller.activeChatId;
      await tester.tap(find.byKey(newChatButtonKey));
      await tester.pumpAndSettle();
      expect(controller.activeChatId, isNot(defaultChatId));
      expect(controller.activeChat.title, '新聊天');
      expect(controller.workspaces.first.chats, hasLength(2));

      await tester.tap(find.byKey(addWorkspaceButtonKey));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AlertDialog, '添加工作区'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '测试项目');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '添加'));
      await tester.pumpAndSettle();

      expect(controller.workspaces, hasLength(2));
      expect(controller.activeWorkspace.name, '测试项目');
      expect(controller.activeWorkspace.rootPath, r'F:\project\demo');
      expect(controller.canUseWorkspaceTools, isTrue);
      expect(find.text('测试项目'), findsWidgets);
      expect(workspaceStore.saveCount, greaterThan(0));

      final String workspaceFirstChatId = controller.activeChatId;
      await tester.tap(find.byKey(newChatButtonKey));
      await tester.pumpAndSettle();
      expect(controller.activeChatId, isNot(workspaceFirstChatId));
      await tester.tap(find.byKey(chatTileKey(workspaceFirstChatId)));
      await tester.pumpAndSettle();
      expect(controller.activeChatId, workspaceFirstChatId);

      await tester.enterText(find.byKey(messageInputKey), '帮我读取文件');
      await tester.tap(find.text('发送'));
      await tester.pump();
      expect(client.calls, hasLength(1));
      expect(client.calls.single.tools, hasLength(5));
      expect(client.calls.single.systemPrompt, contains(r'F:\project\demo'));

      client.add(
        const LlmEvent(LlmEventKind.toolCalls, '', <LlmToolCall>[
          LlmToolCall(
            id: 'call_1',
            name: 'read_file',
            arguments: '{"path":"README.md"}',
          ),
        ]),
      );
      client.add(const LlmEvent(LlmEventKind.done));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump();

      expect(client.calls, hasLength(2));
      expect(find.text('读取文件'), findsOneWidget);
      expect(find.textContaining('hello workspace'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_outline_rounded), findsOneWidget);

      client.add(const LlmEvent(LlmEventKind.content, '摘要内容'));
      client.add(const LlmEvent(LlmEventKind.done));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump();
      expect(find.text('摘要内容'), findsOneWidget);
      expect(controller.busy, isFalse);

      await tester.tap(find.byTooltip('文件'));
      await tester.pumpAndSettle();
      expect(find.text('工作区文件'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('workspace-file-README.md')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('workspace-file-README.md')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(filesEditorFieldKey), findsOneWidget);
      expect(find.textContaining('hello workspace'), findsOneWidget);
      await tester.tap(find.byKey(filesAttachToChatKey));
      await tester.pumpAndSettle();
      expect(find.byTooltip('移除附件'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('attachment-chip-README.md-0')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('compact layout opens workspace drawer and creates a chat', (
    WidgetTester tester,
  ) async {
    setSurface(tester, const Size(390, 844));
    final FakeLlmClient client = FakeLlmClient();
    final MemorySettingsStore store = MemorySettingsStore();
    final ChatController controller = makeController(
      client: client,
      store: store,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: ChatScreen(controller: controller),
      ),
    );
    expect(find.byKey(workspaceSidebarKey), findsNothing);
    expect(find.byKey(appBarNewChatButtonKey), findsOneWidget);
    expect(find.text('Controller'), findsNothing);

    await tester.tap(find.byTooltip('工作区与聊天'));
    await tester.pumpAndSettle();
    expect(find.byKey(workspaceSidebarKey), findsOneWidget);
    expect(find.text('Controller'), findsOneWidget);
    expect(find.text('默认工作区'), findsWidgets);

    final String before = controller.activeChatId;
    await tester.tap(find.byKey(newChatButtonKey));
    await tester.pumpAndSettle();
    expect(controller.activeChatId, isNot(before));
    expect(controller.workspaces.first.chats, hasLength(2));
    expect(find.byKey(workspaceSidebarKey), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('assistant bubble renders successful and failed tool cards', (
    WidgetTester tester,
  ) async {
    setSurface(tester, const Size(1200, 900));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: ListView(
            children: <Widget>[
              ChatItemView(
                compact: false,
                message: ChatMessage(
                  id: 1,
                  kind: ChatKind.assistant,
                  toolCalls: <ChatToolCallRecord>[
                    ChatToolCallRecord(
                      id: 'call_1',
                      name: 'edit_file',
                      arguments: '{"path":"lib/main.dart"}',
                      output: '已编辑 lib/main.dart，替换 1 处',
                      running: false,
                    ),
                    ChatToolCallRecord(
                      id: 'call_2',
                      name: 'read_file',
                      arguments: '{"path":"missing.txt"}',
                      output: '错误：文件不存在：missing.txt',
                      isError: true,
                      running: false,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('编辑文件'), findsOneWidget);
    expect(find.text('lib/main.dart'), findsOneWidget);
    expect(find.textContaining('替换 1 处'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline_rounded), findsOneWidget);
    expect(find.text('读取文件'), findsOneWidget);
    expect(find.text('missing.txt'), findsOneWidget);
    expect(find.textContaining('文件不存在'), findsOneWidget);
    expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
