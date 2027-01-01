import 'dart:convert';

import '../models/chat_models.dart';

/// SSE 解析出的语义事件。
enum SseEventKind { content, reasoning, toolCall, done, error }

class SseEvent {
  const SseEvent(this.kind, [this.text = ''])
    : toolCallIndex = null,
      toolCallId = null,
      toolCallName = null,
      toolArgumentsDelta = '';

  const SseEvent.toolCall({
    required this.toolCallIndex,
    required this.toolArgumentsDelta,
    this.toolCallId,
    this.toolCallName,
  }) : kind = SseEventKind.toolCall,
       text = '';

  final SseEventKind kind;
  final String text;
  final int? toolCallIndex;
  final String? toolCallId;
  final String? toolCallName;
  final String toolArgumentsDelta;
}

/// OpenAI 兼容的 SSE 流解析器，与网络层解耦，便于单元测试。
///
/// 调用方把解码后的文本块喂给 [feed]；解析器会按行拆分、处理 `data:` 负载，
/// 支持 CRLF、`[DONE]`、流内错误对象、`delta.content`、`reasoning_content`、
/// `reasoning` 以及 `message` 形态。响应结束时调用 [finish] 处理没有换行结尾的行。
class SseParser {
  final StringBuffer _buffer = StringBuffer();
  bool _done = false;
  bool _sawData = false;
  bool _sawText = false;

  bool get done => _done;
  bool get sawData => _sawData;
  bool get sawText => _sawText;

  void feed(String chunk, void Function(SseEvent event) onEvent) {
    if (_done || chunk.isEmpty) return;
    _buffer.write(chunk);
    _drainLines(flush: false, onEvent: onEvent);
  }

  void finish(void Function(SseEvent event) onEvent) {
    if (_done) return;
    _drainLines(flush: true, onEvent: onEvent);
  }

  void _drainLines({
    required bool flush,
    required void Function(SseEvent event) onEvent,
  }) {
    final String text = _buffer.toString();
    int start = 0;
    while (!_done) {
      final int idx = text.indexOf('\n', start);
      if (idx < 0) break;
      var line = text.substring(start, idx);
      start = idx + 1;
      if (line.endsWith('\r')) line = line.substring(0, line.length - 1);
      _handleLine(line, onEvent);
    }
    String rest = _done ? '' : text.substring(start);
    _buffer.clear();
    if (rest.isEmpty) return;
    if (flush) {
      if (rest.endsWith('\r')) rest = rest.substring(0, rest.length - 1);
      _handleLine(rest, onEvent);
    } else {
      _buffer.write(rest);
    }
  }

  void _handleLine(String line, void Function(SseEvent event) onEvent) {
    if (_done || line.isEmpty) return;
    if (line.startsWith(':')) return; // SSE 注释 / 心跳
    if (!line.startsWith('data:')) return;
    _sawData = true;
    String payload = line.substring(5);
    payload = payload.replaceFirst(RegExp(r'^[ \t\r]+'), '');
    if (payload.isEmpty) return;
    if (payload == '[DONE]') {
      _done = true;
      onEvent(const SseEvent(SseEventKind.done));
      return;
    }

    dynamic decoded;
    try {
      decoded = jsonDecode(payload);
    } catch (_) {
      return;
    }
    if (decoded is! Map) return;

    final Object? error = decoded['error'];
    if (error != null) {
      String msg;
      if (error is String) {
        msg = error;
      } else if (error is Map && error['message'] is String) {
        msg = error['message'] as String;
      } else {
        msg = payload;
      }
      _done = true;
      onEvent(SseEvent(SseEventKind.error, msg));
      return;
    }

    final Object? choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) return;
    final Object? first = choices.first;
    if (first is! Map) return;
    final Object? delta = first['delta'];
    final Object? message = first['message'];
    final Map<dynamic, dynamic>? src = delta is Map
        ? delta
        : message is Map
        ? message
        : null;
    if (src == null) return;

    final Object? content = src['content'];
    final Object? reasoning = src['reasoning_content'] ?? src['reasoning'];
    if (reasoning is String && reasoning.isNotEmpty) {
      _sawText = true;
      onEvent(SseEvent(SseEventKind.reasoning, reasoning));
    }
    if (content is String && content.isNotEmpty) {
      _sawText = true;
      onEvent(SseEvent(SseEventKind.content, content));
    }
    final Object? toolCalls = src['tool_calls'];
    if (toolCalls is List) {
      for (int i = 0; i < toolCalls.length; i++) {
        final Object? item = toolCalls[i];
        if (item is! Map) continue;
        final int index = (item['index'] as num?)?.toInt() ?? i;
        final String? id = item['id'] as String?;
        final Object? fn = item['function'];
        String? name;
        String argsDelta = '';
        if (fn is Map) {
          if (fn['name'] is String) name = fn['name'] as String;
          if (fn['arguments'] is String) {
            argsDelta = fn['arguments'] as String;
          }
        }
        if ((id != null && id.isNotEmpty) ||
            (name != null && name.isNotEmpty) ||
            argsDelta.isNotEmpty) {
          onEvent(
            SseEvent.toolCall(
              toolCallIndex: index,
              toolCallId: id,
              toolCallName: name,
              toolArgumentsDelta: argsDelta,
            ),
          );
        }
      }
    }
  }
}

/// 非流式回退：解析完整的 chat/completions JSON 响应。
class NonStreamReply {
  const NonStreamReply({
    this.content = '',
    this.reasoning = '',
    this.error = '',
    this.toolCalls = const <LlmToolCall>[],
    this.recognized = false,
  });

  final String content;
  final String reasoning;
  final String error;
  final List<LlmToolCall> toolCalls;
  final bool recognized;
}

NonStreamReply parseNonStreamReply(String body) {
  if (body.trim().isEmpty) return const NonStreamReply();
  dynamic decoded;
  try {
    decoded = jsonDecode(body);
  } catch (_) {
    return const NonStreamReply();
  }
  if (decoded is! Map) return const NonStreamReply();

  String error = '';
  final Object? e = decoded['error'];
  if (e is String) {
    error = e;
  } else if (e is Map && e['message'] is String) {
    error = e['message'] as String;
  }

  String content = '';
  String reasoning = '';
  final List<LlmToolCall> toolCalls = <LlmToolCall>[];
  final Object? choices = decoded['choices'];
  if (choices is List && choices.isNotEmpty && choices.first is Map) {
    final Object? message = (choices.first as Map)['message'];
    if (message is Map) {
      if (message['content'] is String) content = message['content'] as String;
      final Object? r = message['reasoning_content'] ?? message['reasoning'];
      if (r is String) reasoning = r;
      final Object? calls = message['tool_calls'];
      if (calls is List) {
        for (int i = 0; i < calls.length; i++) {
          final Object? item = calls[i];
          if (item is! Map) continue;
          final Object? fn = item['function'];
          if (fn is! Map) continue;
          final String name = (fn['name'] as String?) ?? '';
          String arguments = '';
          if (fn['arguments'] is String) {
            arguments = fn['arguments'] as String;
          } else if (fn['arguments'] != null) {
            arguments = jsonEncode(fn['arguments']);
          }
          if (name.isEmpty) continue;
          toolCalls.add(
            LlmToolCall(
              id: (item['id'] as String?) ?? 'call_$i',
              name: name,
              arguments: arguments,
            ),
          );
        }
      }
    }
  }
  return NonStreamReply(
    content: content,
    reasoning: reasoning,
    error: error,
    toolCalls: List<LlmToolCall>.unmodifiable(toolCalls),
    recognized: true,
  );
}
