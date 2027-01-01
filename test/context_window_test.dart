import 'package:flutter_test/flutter_test.dart';
import 'package:llm_chat_flutter/src/models/chat_models.dart';
import 'package:llm_chat_flutter/src/services/context_window.dart';

void main() {
  test('estimates CJK and ASCII token counts', () {
    expect(estimateTokenCount(''), 0);
    expect(estimateTokenCount('abcd'), 1);
    expect(estimateTokenCount('abcde'), 2);
    expect(estimateTokenCount('你好abcd'), 3);
  });

  test('trims oldest messages while keeping the latest user turn', () {
    const List<ChatTurn> messages = <ChatTurn>[
      ChatTurn(role: 'user', content: 'u1'),
      ChatTurn(role: 'assistant', content: 'a1'),
      ChatTurn(role: 'user', content: 'u2'),
      ChatTurn(role: 'assistant', content: 'a2'),
      ChatTurn(role: 'user', content: 'latest'),
    ];

    // 短消息按 1 个 token + 4 个消息开销，latest 为 2 个 token；预算 16 时保留最后一组问答。
    final List<ChatTurn> trimmed = trimMessagesToContext(messages, 16);
    expect(trimmed.map((m) => m.content).toList(), <String>[
      'u2',
      'a2',
      'latest',
    ]);

    // 预算不足一组问答时，移除开头的 assistant，保留当前用户消息。
    final List<ChatTurn> smallest = trimMessagesToContext(messages, 15);
    expect(smallest.map((m) => m.content).toList(), <String>['latest']);
  });

  test('always keeps the latest message even when it exceeds the budget', () {
    const List<ChatTurn> messages = <ChatTurn>[
      ChatTurn(role: 'user', content: 'older'),
      ChatTurn(role: 'assistant', content: 'older-answer'),
      ChatTurn(role: 'user', content: 'very-long-current-message'),
    ];
    final List<ChatTurn> trimmed = trimMessagesToContext(messages, 1);
    expect(trimmed, hasLength(1));
    expect(trimmed.single.content, 'very-long-current-message');
    expect(trimMessagesToContext(const <ChatTurn>[], 10), isEmpty);
  });

  test(
    'keeps assistant tool calls and tool results with the active user turn',
    () {
      const List<ChatTurn> messages = <ChatTurn>[
        ChatTurn(role: 'user', content: 'older question'),
        ChatTurn(role: 'assistant', content: 'older answer'),
        ChatTurn(role: 'user', content: 'read README'),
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
          content: 'result',
          toolCallId: 'call_1',
          name: 'read_file',
        ),
      ];

      final List<ChatTurn> trimmed = trimMessagesToContext(messages, 10);
      expect(trimmed.map((ChatTurn t) => t.role).toList(), <String>[
        'user',
        'assistant',
        'tool',
      ]);
      expect(trimmed.first.content, 'read README');
      expect(trimmed[1].toolCalls.single.id, 'call_1');
      expect(trimmed[2].toolCallId, 'call_1');
    },
  );
}
