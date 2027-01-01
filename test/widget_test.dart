import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:llm_chat_flutter/src/models/chat_models.dart';
import 'package:llm_chat_flutter/src/models/settings.dart';
import 'package:llm_chat_flutter/src/screens/chat_screen.dart';
import 'package:llm_chat_flutter/src/screens/settings_screen.dart';
import 'package:llm_chat_flutter/src/services/llm_client.dart';
import 'package:llm_chat_flutter/src/state/chat_controller.dart';
import 'package:llm_chat_flutter/src/theme.dart';
import 'package:llm_chat_flutter/src/widgets/input_card.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';

void main() {
  Widget wrap(ChatController controller) {
    return MaterialApp(
      theme: buildAppTheme(),
      home: ChatScreen(controller: controller),
    );
  }

  void setSurface(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  ChatController makeController(
    FakeLlmClient client,
    MemorySettingsStore store,
  ) {
    final controller = ChatController(
      client: client,
      store: store,
      settings: Settings.defaults.copyWith(apiKey: 'sk-test'),
    );
    addTearDown(controller.dispose);
    return controller;
  }

  testWidgets('wide layout: send with button, stream reply, finish', (
    WidgetTester tester,
  ) async {
    setSurface(tester, const Size(1200, 900));
    final FakeLlmClient client = FakeLlmClient();
    final MemorySettingsStore store = MemorySettingsStore();
    final ChatController controller = makeController(client, store);

    await tester.pumpWidget(wrap(controller));
    expect(find.text('Controller'), findsOneWidget);
    expect(find.text('开始新的对话吧'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(1));

    await tester.enterText(find.byKey(messageInputKey), '你好');
    await tester.tap(find.text('发送'));
    await tester.pump();
    expect(controller.busy, isTrue);
    expect(find.text('停止'), findsOneWidget);

    client.add(const LlmEvent(LlmEventKind.reasoning, '想一想'));
    client.add(const LlmEvent(LlmEventKind.content, '回答内容'));
    await tester.pump();
    expect(find.text('回答内容'), findsOneWidget);
    expect(find.text('想一想'), findsOneWidget);
    expect(find.text('思考过程'), findsOneWidget);

    client.add(const LlmEvent(LlmEventKind.done));
    await tester.pump();
    expect(controller.busy, isFalse);
    expect(find.text('发送'), findsOneWidget);
    expect(find.text('停止'), findsNothing);
    expect(find.text('回答内容'), findsOneWidget);
  });

  testWidgets('pressing Enter sends the message', (WidgetTester tester) async {
    setSurface(tester, const Size(1200, 900));
    final FakeLlmClient client = FakeLlmClient();
    final MemorySettingsStore store = MemorySettingsStore();
    final ChatController controller = makeController(client, store);

    await tester.pumpWidget(wrap(controller));
    await tester.enterText(find.byKey(messageInputKey), '回车发送');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(controller.busy, isTrue);
    expect(controller.messages.first.kind, ChatKind.user);
    expect(controller.messages.first.content, '回车发送');
    expect(controller.messages.last.kind, ChatKind.assistant);

    client.add(const LlmEvent(LlmEventKind.content, '收到'));
    await tester.pump();
    expect(find.text('收到'), findsOneWidget);
    client.add(const LlmEvent(LlmEventKind.done));
    await tester.pump();
    expect(controller.busy, isFalse);
  });

  testWidgets('assistant replies are rendered as Markdown in chat bubbles', (
    WidgetTester tester,
  ) async {
    setSurface(tester, const Size(1200, 900));
    final FakeLlmClient client = FakeLlmClient();
    final MemorySettingsStore store = MemorySettingsStore();
    final ChatController controller = makeController(client, store);

    await tester.pumpWidget(wrap(controller));
    await tester.enterText(find.byKey(messageInputKey), '展示 Markdown');
    await tester.tap(find.text('发送'));
    await tester.pump();
    client.add(
      const LlmEvent(
        LlmEventKind.content,
        '# 回复标题\n\n- 列表项\n\n```dart\nprint(1);\n```',
      ),
    );
    client.add(const LlmEvent(LlmEventKind.done));
    await tester.pump();

    expect(find.text('回复标题'), findsOneWidget);
    expect(find.textContaining('列表项'), findsOneWidget);
    expect(find.text('dart'), findsOneWidget);
    expect(find.textContaining('print(1);'), findsOneWidget);
    expect(find.text('复制'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('error before output shows error bubble and restores input', (
    WidgetTester tester,
  ) async {
    setSurface(tester, const Size(1200, 900));
    final FakeLlmClient client = FakeLlmClient();
    final MemorySettingsStore store = MemorySettingsStore();
    final ChatController controller = makeController(client, store);

    await tester.pumpWidget(wrap(controller));
    await tester.enterText(find.byKey(messageInputKey), '会失败的输入');
    await tester.tap(find.text('发送'));
    await tester.pump();
    expect(controller.busy, isTrue);

    client.addError(const LlmException('HTTP 401\ninvalid api key'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(controller.busy, isFalse);
    expect(find.textContaining('HTTP 401'), findsOneWidget);
    expect(find.text('请求出错'), findsOneWidget);
    expect(find.text('发送'), findsOneWidget);
    final EditableText input = tester.widget<EditableText>(
      find.descendant(
        of: find.byKey(messageInputKey),
        matching: find.byType(EditableText),
      ),
    );
    expect(input.controller.text, '会失败的输入');
  });

  testWidgets(
    'compact layout hides settings until toggled, then shows all fields',
    (WidgetTester tester) async {
      setSurface(tester, const Size(390, 844));
      final FakeLlmClient client = FakeLlmClient();
      final MemorySettingsStore store = MemorySettingsStore();
      final ChatController controller = makeController(client, store);

      await tester.pumpWidget(wrap(controller));
      expect(find.text('开始新的对话吧'), findsOneWidget);
      expect(find.text('在下方输入问题，点按发送按钮开始对话'), findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(1));
      expect(find.byIcon(Icons.tune_rounded), findsOneWidget);
      expect(find.text('Base URL'), findsNothing);

      await tester.tap(find.byIcon(Icons.tune_rounded));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNWidgets(4));
      expect(find.text('Base URL'), findsOneWidget);
      expect(find.text('API Key'), findsOneWidget);
      expect(find.text('模型'), findsOneWidget);
      expect(find.text('思考等级'), findsOneWidget);
      expect(find.text('上下文长度'), findsOneWidget);
      expect(find.text('配置自动保存'), findsNothing);
      expect(find.text('保存配置'), findsOneWidget);
      expect(find.text('设置'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 编辑配置会更新控制器
      await tester.enterText(find.byKey(settingsApiKeyFieldKey), 'sk-new-key');
      expect(controller.settings.apiKey, 'sk-new-key');
    },
  );

  testWidgets(
    'settings screen supports reasoning effort, custom context length, and explicit save',
    (WidgetTester tester) async {
      setSurface(tester, const Size(1200, 900));
      final FakeLlmClient client = FakeLlmClient();
      final MemorySettingsStore store = MemorySettingsStore();
      final ChatController controller = makeController(client, store);

      await tester.pumpWidget(wrap(controller));
      expect(find.byType(TextField), findsNWidgets(1));
      await tester.tap(find.byIcon(Icons.tune_rounded));
      await tester.pumpAndSettle();
      expect(find.text('思考等级'), findsOneWidget);
      expect(find.text('上下文长度'), findsOneWidget);
      expect(controller.settings.reasoningEffort, ReasoningEffort.auto);
      expect(controller.settings.contextLength, 32768);

      await tester.ensureVisible(find.byKey(settingsReasoningEffortFieldKey));
      await tester.tap(find.byKey(settingsReasoningEffortFieldKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('高').last);
      await tester.pumpAndSettle();
      expect(controller.settings.reasoningEffort, ReasoningEffort.high);

      await tester.ensureVisible(find.byKey(settingsContextLengthFieldKey));
      await tester.enterText(find.byKey(settingsContextLengthFieldKey), '0');
      await tester.pump();
      expect(find.text('请输入大于 0 的整数'), findsOneWidget);
      await tester.tap(find.byKey(settingsSaveButtonKey));
      await tester.pump();
      expect(store.saved.contextLength, isNot(0));

      await tester.enterText(
        find.byKey(settingsContextLengthFieldKey),
        '12000',
      );
      await tester.pump();
      expect(controller.settings.contextLength, 12000);
      await tester.tap(find.byKey(settingsSaveButtonKey));
      await tester.pumpAndSettle();
      expect(store.saved.contextLength, 12000);
      expect(store.saved.reasoningEffort, ReasoningEffort.high);
      expect(find.text('配置已保存'), findsWidgets);
    },
  );

  testWidgets('compact layout: send and stop while streaming', (
    WidgetTester tester,
  ) async {
    setSurface(tester, const Size(390, 844));
    final FakeLlmClient client = FakeLlmClient();
    final MemorySettingsStore store = MemorySettingsStore();
    final ChatController controller = makeController(client, store);

    await tester.pumpWidget(wrap(controller));
    await tester.enterText(find.byKey(messageInputKey), '移动端消息');
    await tester.tap(find.text('发送'));
    await tester.pump();
    expect(controller.busy, isTrue);
    expect(find.text('停止'), findsOneWidget);

    client.add(const LlmEvent(LlmEventKind.content, '部分'));
    await tester.pump();
    expect(find.text('部分'), findsOneWidget);

    await tester.tap(find.text('停止'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(controller.busy, isFalse);
    expect(find.text('已停止生成'), findsOneWidget);
    expect(find.text('发送'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('clear button removes conversation', (WidgetTester tester) async {
    setSurface(tester, const Size(1200, 900));
    final FakeLlmClient client = FakeLlmClient();
    final MemorySettingsStore store = MemorySettingsStore();
    final ChatController controller = makeController(client, store);

    await tester.pumpWidget(wrap(controller));
    await tester.enterText(find.byKey(messageInputKey), '你好');
    await tester.tap(find.text('发送'));
    await tester.pump();
    client.add(const LlmEvent(LlmEventKind.content, '世界'));
    client.add(const LlmEvent(LlmEventKind.done));
    await tester.pump();
    expect(find.text('世界'), findsOneWidget);

    await tester.tap(find.text('清空对话'));
    await tester.pump();
    expect(find.text('世界'), findsNothing);
    expect(find.text('开始新的对话吧'), findsOneWidget);
    expect(controller.messages, isEmpty);
  });
}
