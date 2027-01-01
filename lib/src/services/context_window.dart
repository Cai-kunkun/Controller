import '../models/chat_models.dart';

/// 估算文本的 token 数：CJK 等宽字符按 1 字符约 1 token，其余字符按 4 字符约 1 token。
///
/// 这是不依赖模型词表的近似值，用于在客户端按上下文长度裁剪历史消息。
int estimateTokenCount(String text) {
  if (text.isEmpty) return 0;
  int wide = 0;
  int narrow = 0;
  for (final int rune in text.runes) {
    if (rune >= 0x2E80) {
      wide++;
    } else {
      narrow++;
    }
  }
  return wide + (narrow / 4).ceil();
}

/// 按上下文 token 预算裁剪消息，从最新消息向前保留。
///
/// 最后一条消息（当前用户输入）始终保留，即使它单独超过预算；裁剪后若开头是
/// assistant 消息，会将其移除，避免发送以 assistant 开头的历史。
List<ChatTurn> trimMessagesToContext(List<ChatTurn> messages, int maxTokens) {
  if (messages.isEmpty) return const <ChatTurn>[];

  final List<ChatTurn> keptReversed = <ChatTurn>[];
  int used = 0;
  int firstKeptIndex = messages.length - 1;
  for (int i = messages.length - 1; i >= 0; i--) {
    final ChatTurn message = messages[i];
    final int cost = _turnCost(message);
    final bool isLatest = i == messages.length - 1;
    if (!isLatest && used + cost > maxTokens) break;
    keptReversed.add(message);
    firstKeptIndex = i;
    used += cost;
  }

  final List<ChatTurn> ordered = keptReversed.reversed.toList();
  // 工具调用结果必须与发起它的 assistant tool_calls 消息、以及当前用户请求
  // 一起保留，即使这组消息超出预算，也要保持请求协议合法。
  final ChatTurn first = ordered.first;
  final bool startsWithToolExchange =
      first.role == 'tool' ||
      (first.role == 'assistant' && first.toolCalls.isNotEmpty);
  if (startsWithToolExchange) {
    int userIndex = -1;
    for (int i = firstKeptIndex - 1; i >= 0; i--) {
      if (messages[i].role == 'user') {
        userIndex = i;
        break;
      }
    }
    if (userIndex >= 0) {
      ordered.insertAll(0, messages.sublist(userIndex, firstKeptIndex));
    }
  }

  while (ordered.length > 1 && ordered.first.role != 'user') {
    ordered.removeAt(0);
  }
  return ordered;
}

int _turnCost(ChatTurn turn) {
  int cost = estimateTokenCount(turn.content) + 4;
  for (final LlmToolCall call in turn.toolCalls) {
    cost += estimateTokenCount(call.name) + estimateTokenCount(call.arguments);
  }
  return cost;
}
